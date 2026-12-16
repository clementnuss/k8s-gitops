{{- if eq (index .Node.Data "diskType" | default "nvme") "nvme" }}
---
# Longhorn disks only on NVMe nodes (createDefaultDiskLabeledNodes): rebuilds on SATA starve etcd
apiVersion: v1alpha1
kind: KubeNodeConfig
labels:
  node.longhorn.io/create-default-disk: "true"
{{- end }}
