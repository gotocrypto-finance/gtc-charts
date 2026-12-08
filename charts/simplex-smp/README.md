# SimpleX on Kubernetes

Deploys an SMP relay and optionally XFTP for attachments, Chat Relay for channels, and coturn for WebRTC calls.

## Full stack on worker2

Use the [worker2 values](worker2-values.yaml) with a fresh install. Verify the node label with
`kubectl get nodes -L kubernetes.io/hostname`, and set the DNS A record for
`s.gotocrypto.finance` to worker2's public IPv4.

Allow inbound traffic to worker2 in the Hetzner firewall and on the host:

| Purpose | Public port | Transport |
|---|---:|---|
| SMP messages and call signalling | 30281 | TCP |
| XFTP files | 30443 | TCP |
| STUN/TURN listener | 33478 | UDP and TCP |
| TURN media allocations | 49160–49200 | UDP |

Chat Relay creates its address on your SMP server and uses your XFTP. It shares the application pod and needs no separate inbound port. The pod needs to be able to reach the public SMP and XFTP endpoints. No HTTP ingress is required. TURN runs in its own pod with host networking, so the namespace must allow `hostNetwork`. Its listening IP defaults to the public IPv4. For a node behind NAT, set `turn.listenIP` to the interface address and forward TURN ports without changing their numbers.

Prepare these two Kubernetes Secrets in namespace `simplex` before installing:

- `simplex-server-auth` with keys `PASS` and `XFTP_PASS` for SMP and XFTP. Use separate random alphanumeric passwords.
- `simplex-turn-auth` with keys `TURN_USERNAME` and `TURN_PASSWORD`. Generate a strong password. Use only letters, digits, underscores and hyphens.

```sh
helm install simplex-smp ./charts/simplex-smp -n simplex --create-namespace \
  -f ./charts/simplex-smp/worker2-values.yaml \
  --set-string turn.publicIP=PUBLIC_IPV4_WORKER2
```

For an existing release, uninstall it before a clean install. StatefulSet PVCs
are retained by default. Keep the existing claim if you want to reuse the
SMP identity and it can mount on worker2. For a fresh identity, back up and
delete only the old SimpleX claim, or install under a new release name.

```sh
kubectl -n simplex get pods,svc,pvc -o wide
kubectl -n simplex logs statefulset/simplex-smp-simplex-smp -c smp-server
kubectl -n simplex logs statefulset/simplex-smp-simplex-smp -c xftp-server
kubectl -n simplex logs statefulset/simplex-smp-simplex-smp -c chat-relay
```

In the app, add the logged SMP and XFTP addresses in **Network & servers → Your servers**. Use
`:30281` and `:30443` respectively after the hostname when the log omits the public port.
Add the address printed by `chat-relay` as a **Chat relay** on clients with channel support.
Treat SMP and XFTP URLs containing upload or queue creation passwords as credentials.

On both devices, set **Audio & video calls → WebRTC ICE servers** to your own ICE servers:

```text
stun:s.gotocrypto.finance:33478
turn:USERNAME:PASSWORD@s.gotocrypto.finance:33478
```

Keep **Always use relay** off for peer-to-peer with TURN fallback. Enable it temporarily on both devices for a test call between two different networks to verify your TURN relay.

## Networking

Expose inbound TCP `5223` and point `server.address` to the load balancer with an A/AAAA record. SMP is raw TLS/TCP, so an ordinary HTTP Ingress is not used. Do not expose the administrative control port `5224`.

## Storage

One `10Gi` PVC is enabled by default. It holds SMP `config/` and `state/`,
XFTP `xftp/{config,state,files}/` and the Chat Relay SQLite database in
`chat-relay/`. These paths are mounted separately with `subPath`. XFTP uses
an `8gb` quota to leave space for the other components. TURN receives its
configuration from Kubernetes and has no persistent call state.
Losing the volume changes server identities and invalidates existing queues.

For a disposable test relay, set `persistence.enabled=false`.

Upgrading from chart `0.1.x` requires a fresh StatefulSet or a manual data migration because Kubernetes does not allow changing existing `volumeClaimTemplates` from two claims to one.

## Installation

```sh
helm upgrade --install simplex-smp gtc/simplex-smp \
  --namespace simplex \
  --create-namespace \
  --set server.address=smp.example.com
```

For production, provide an existing Secret containing `PASS`:

```yaml
server:
  address: smp.example.com
  existingSecret: simplex-smp-password
  existingSecretKey: PASS
```
