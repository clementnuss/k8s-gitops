#!/usr/bin/env bash
# topf healthcheckProvider, called as: longhorn-healthcheck.sh healthcheck <clusterName> <nodeName>
# Waits until all Longhorn volumes in use are healthy. Run topf from setup/talos.
set -euo pipefail

KUBECONFIG=$(mktemp)
export KUBECONFIG
trap 'rm -f "$KUBECONFIG"' EXIT
# own kubeconfig so the check can't hit whatever cluster the current context points to
topf kubeconfig --validity 1h > "$KUBECONFIG"

# detached volumes are unused and always report "unknown"
unhealthy() {
  kubectl get volumes.longhorn.io -A -o json --request-timeout=10s | jq -r '
    .items[] | select(.status.state != "detached" and .status.robustness != "healthy")
    | "\(.metadata.name) \(.status.state) \(.status.robustness)"'
}

echo "waiting for Longhorn volumes after changing $3" >&2
deadline=$((SECONDS + ${TIMEOUT:-1800}))
while true; do
  if out=$(unhealthy) && [[ -z $out ]]; then
    break
  fi
  if ((SECONDS >= deadline)); then
    echo "Longhorn volumes still not healthy:" >&2
    echo "$out" >&2
    exit 1
  fi
  sleep "${INTERVAL:-15}"
done
