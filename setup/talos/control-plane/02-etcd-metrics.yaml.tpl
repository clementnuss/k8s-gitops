{{- /* live version, else the configured one (offline render) */ -}}
{{- $talos := .Node.RuntimeData.TalosVersion | default .Node.TalosVersion | default .TalosVersion }}
---
{{- if semverCompare ">= 1.15.0-0" $talos }}
# Talos 1.15 moved cluster.etcd to EtcdMemberConfig; both can't coexist
apiVersion: v1alpha1
kind: EtcdMemberConfig
extraArgs:
  listen-metrics-urls: http://0.0.0.0:2381
{{- else }}
cluster:
  etcd:
    extraArgs:
      listen-metrics-urls: http://0.0.0.0:2381
{{- end }}
