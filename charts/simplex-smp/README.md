# SimpleX on Kubernetes

Deploys an SMP relay and optionally XFTP for attachments, Chat Relay for channels, and coturn for WebRTC calls.

## Full stack on worker2

Use chart `0.3.1` or later for this setup. Version `0.3.1` includes the
`NET_BIND_SERVICE` capability required to execute the coturn binary.

### 1. Prepare Kubernetes, DNS and the firewall

```sh
kubectl config current-context
kubectl get nodes -L kubernetes.io/hostname
kubectl get storageclass
helm list -n simplex
```

Confirm that the target node has the label `kubernetes.io/hostname=worker2`.
Set a DNS-only A record for `s.gotocrypto.finance` to its public IPv4 address.
If you use Cloudflare, leave the HTTP proxy disabled for this record. The
namespace must allow the TURN pod to use `hostNetwork`. The StatefulSet
requires a default StorageClass or an explicit `persistence.storageClass`.

Allow inbound traffic to worker2 in the Hetzner firewall and on the host:

| Purpose | Public port | Transport |
|---|---:|---|
| SMP messages and call signalling | 30281 | TCP |
| XFTP files | 30443 | TCP |
| STUN/TURN listener | 33478 | UDP and TCP |
| TURN media allocations | 49160–49200 | UDP |

Chat Relay creates its address on your SMP server and uses your XFTP. It shares the application pod and needs no separate inbound port. The pod needs to be able to reach the public SMP and XFTP endpoints. No HTTP ingress is required. TURN runs in its own pod with host networking, so the namespace must allow `hostNetwork`. Its listening IP defaults to the public IPv4. For a node behind NAT, set `turn.listenIP` to the interface address and forward TURN ports without changing their numbers.

### 2. Generate and store the credentials

Run the following on the machine where you run `kubectl`. It uses OpenSSL
to generate three independent passwords and passes them to Kubernetes over
stdin. The values stay out of Helm arguments and command history.

```sh
(
  set -eu
  kubectl get namespace simplex >/dev/null || kubectl create namespace simplex

  smp_pass=$(openssl rand -hex 24)
  xftp_pass=$(openssl rand -hex 24)
  printf 'PASS=%s\nXFTP_PASS=%s\n' "$smp_pass" "$xftp_pass" |
    kubectl -n simplex create secret generic simplex-server-auth \
      --from-env-file=/dev/stdin

  turn_pass=$(openssl rand -hex 24)
  printf 'TURN_USERNAME=simplex\nTURN_PASSWORD=%s\n' "$turn_pass" |
    kubectl -n simplex create secret generic simplex-turn-auth \
      --from-env-file=/dev/stdin
)

kubectl -n simplex get secret simplex-server-auth simplex-turn-auth
```

For a retry, run only the creation block for the missing Secret. If you reuse
an initialized PVC, keep the SMP and XFTP passwords already stored in the
server configuration. The containers use those Secret values on first
initialization.

### 3. Install the chart

From the root of the `gtc-charts` checkout, replace the placeholder with
worker2's public IPv4 and install with the [worker2 values](worker2-values.yaml).

```sh
helm install simplex-smp ./charts/simplex-smp -n simplex \
  -f ./charts/simplex-smp/worker2-values.yaml \
  --set-string turn.publicIP=PUBLIC_IPV4_WORKER2 \
  --wait --timeout 10m
```

Once your Helm repository lists the release, you can install the same
version from there. Keep `worker2-values.yaml` from the chart checkout.

```sh
helm repo update gtc
helm search repo gtc/simplex-smp --versions
helm install simplex-smp gtc/simplex-smp --version 0.3.1 -n simplex \
  -f ./charts/simplex-smp/worker2-values.yaml \
  --set-string turn.publicIP=PUBLIC_IPV4_WORKER2 \
  --wait --timeout 10m
```

An existing `simplex-smp-0.2.x` or `0.3.x` release with a compatible PVC
can use `helm upgrade` with the same arguments. Preserve the existing
claim template values and check that its volume can mount on worker2.
For a clean install, first uninstall the old release. Kubernetes retains
StatefulSet claims by default. If you want a fresh server identity and empty
queues, back up and remove only the old SimpleX PVC before reinstalling with
the same release name.

### 4. Verify the rollout and collect the addresses

```sh
kubectl -n simplex get pods,svc,pvc -o wide
kubectl -n simplex logs statefulset/simplex-smp-simplex-smp -c smp-server |
  grep 'Server address:'
kubectl -n simplex logs statefulset/simplex-smp-simplex-smp -c xftp-server |
  grep 'Server address:'
kubectl -n simplex logs statefulset/simplex-smp-simplex-smp -c chat-relay
kubectl -n simplex logs deployment/simplex-smp-simplex-smp-turn -c coturn --tail=40
```

Check that both pods are ready on `worker2`, the PVC is `Bound`, and the Service
shows NodePorts `30281` and `30443`. Save the Chat Relay link printed at
first start. Keep SMP and XFTP URLs containing passwords private.

### 5. Configure messages, files and channels in SimpleX Chat

Open **Settings → Network & servers → Your servers → Add server**.

1. Select the SMP/message server type. Paste the logged address with the public port `30281`, for example `smp://FINGERPRINT:PASSWORD@s.gotocrypto.finance:30281`. Run the app's server test and save.
2. Select the XFTP/file server type. Paste the logged address with the public port `30443`, for example `xftp://FINGERPRINT:PASSWORD@s.gotocrypto.finance:30443`. Test and save.
3. Select **Chat relay** and paste the link from the `chat-relay` logs. Tap **Test relay**, then **Save servers**. Enable **Use for new channels**. For an existing channel you own, open its info and choose **Chat relays → Add relay**.

If you want new conversations and uploads to use your own infrastructure,
disable the preset SMP and XFTP servers after the tests pass. Existing
conversations keep their receiving queues. Use **Change receiving address**
while the old server is online, or create a new invitation if the old queues
were deleted. Test a new conversation and send a file from one client to another.

### 6. Configure and test voice and video

Read the credentials in a private terminal:

```sh
kubectl -n simplex get secret simplex-turn-auth \
  -o jsonpath='{.data.TURN_USERNAME}' | base64 -d
printf '\n'
kubectl -n simplex get secret simplex-turn-auth \
  -o jsonpath='{.data.TURN_PASSWORD}' | base64 -d
printf '\n'
```

On both devices, open **Settings → Audio & video calls → WebRTC ICE servers**.
Enable **Configure ICE servers**, replace the preset entries with these lines,
substitute the actual username and password, and save.

```text
stun:s.gotocrypto.finance:33478
turn:USERNAME:PASSWORD@s.gotocrypto.finance:33478?transport=udp
turn:USERNAME:PASSWORD@s.gotocrypto.finance:33478?transport=tcp
```

Enable **Always use relay** temporarily on both devices and test a call between
two different networks, such as Wi-Fi and mobile data. Check for audio in both
directions. After the test, turn it off for direct calls with your TURN server
as fallback, or leave it on to route calls through TURN.

See the SimpleX guides for [server settings](https://simplex.chat/docs/guide/app-settings.html#network--servers),
[channels](https://simplex.chat/docs/guide/channels.html#chat-relays) and
[audio and video calls](https://simplex.chat/docs/guide/audio-video-calls.html#advanced-call-settings).

## SMP-only networking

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
