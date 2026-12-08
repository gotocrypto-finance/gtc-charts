{{- define "simplex-smp.xftpContainer" -}}
- name: xftp-server
  image: {{ .Values.xftp.image | quote }}
  env:
    - name: ADDR
      value: {{ .Values.server.address | quote }}
    - name: QUOTA
      value: {{ .Values.xftp.quota | quote }}
    - name: PASS
      {{- if .Values.xftp.existingSecret }}
      valueFrom:
        secretKeyRef:
          name: {{ .Values.xftp.existingSecret | quote }}
          key: {{ .Values.xftp.existingSecretKey | quote }}
      {{- else }}
      value: ""
      {{- end }}
  ports:
    - name: xftp
      containerPort: 443
  startupProbe:
    tcpSocket:
      port: xftp
    periodSeconds: 2
    failureThreshold: 60
  readinessProbe:
    tcpSocket:
      port: xftp
  lifecycle:
    preStop:
      exec:
        command: ["/bin/sh", "-ec", "kill -INT 1; while kill -0 1 2>/dev/null; do sleep 1; done"]
  securityContext:
    allowPrivilegeEscalation: false
    capabilities:
      drop: ["ALL"]
      add: ["NET_BIND_SERVICE"]
  volumeMounts:
    - name: data
      mountPath: /etc/opt/simplex-xftp
      subPath: xftp/config
    - name: data
      mountPath: /var/opt/simplex-xftp
      subPath: xftp/state
    - name: data
      mountPath: /srv/xftp
      subPath: xftp/files
{{- end }}
