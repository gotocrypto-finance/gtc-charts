{{- define "simplex-smp.relayContainer" -}}
- name: chat-relay
  image: {{ .Values.xftp.image | quote }}
  command: ["/bin/sh", "-ec"]
  args:
    - |
      until [ -s /smp/fingerprint ] && [ -s /xftp/fingerprint ]; do sleep 2; done
      smp_auth=$(cat /smp/fingerprint)
      xftp_auth=$(cat /xftp/fingerprint)
      if [ -n "$SMP_PASS" ]; then smp_auth="$smp_auth:$SMP_PASS"; fi
      if [ -n "$XFTP_PASS" ]; then xftp_auth="$xftp_auth:$XFTP_PASS"; fi
      smp="smp://$smp_auth@$PUBLIC_HOST:$SMP_PORT"
      xftp="xftp://$xftp_auth@$PUBLIC_HOST:$XFTP_PORT"
      exec /cli/simplex-chat --relay --headless --yes-migrate \
        --user-display-name "$RELAY_NAME" -d /relay/relay \
        --server "$smp" --relay-address-server "$smp" --xftp-server "$xftp"
  env:
    - name: RELAY_NAME
      value: {{ .Values.chatRelay.displayName | quote }}
    - name: HOME
      value: /relay
    - name: PUBLIC_HOST
      value: {{ .Values.server.address | quote }}
    - name: SMP_PORT
      value: {{ .Values.chatRelay.smpPublicPort | quote }}
    - name: XFTP_PORT
      value: {{ .Values.chatRelay.xftpPublicPort | quote }}
    - name: SMP_PASS
      valueFrom:
        secretKeyRef:
          name: {{ include "simplex-smp.secretName" . | quote }}
          key: {{ .Values.server.existingSecretKey | quote }}
    - name: XFTP_PASS
      {{- if .Values.xftp.existingSecret }}
      valueFrom:
        secretKeyRef:
          name: {{ .Values.xftp.existingSecret | quote }}
          key: {{ .Values.xftp.existingSecretKey | quote }}
      {{- else }}
      value: ""
      {{- end }}
  securityContext:
    allowPrivilegeEscalation: false
    capabilities:
      drop: ["ALL"]
    runAsUser: 1000
    runAsGroup: 1000
    runAsNonRoot: true
  volumeMounts:
    - name: relay-cli
      mountPath: /cli
      readOnly: true
    - name: data
      mountPath: /relay
      subPath: chat-relay
    - name: data
      mountPath: /smp
      subPath: config
      readOnly: true
    - name: data
      mountPath: /xftp
      subPath: xftp/config
      readOnly: true
{{- end }}
