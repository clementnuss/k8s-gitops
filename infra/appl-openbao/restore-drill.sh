#!/bin/sh
# DR drill: restore an OpenBao raft snapshot from kopiur into a throwaway local
# container, unseal it with the production unseal key and check that the
# secrets DR depends on are there. Touches nothing in the cluster.
#
# usage: restore-drill.sh [-r repo] [-s snapshot-id] [-f file.snap] [-k]
#   -r  kopia.sh repo name (default kopia-main; kopia-main-to-backblaze if the NAS is down)
#   -s  kopia snapshot id (default: latest)
#   -f  use a local snapshot file instead of kopia
#   -k  keep the container running afterwards (BAO_ADDR=http://127.0.0.1:18200)
# The unseal key is read from $OPENBAO_UNSEAL_KEY, else prompted for.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
repo=kopia-main snap_id= file= keep=
while getopts r:s:f:k o; do
    case $o in
    r) repo=$OPTARG ;; s) snap_id=$OPTARG ;; f) file=$OPTARG ;; k) keep=1 ;;
    *) sed -n '6,11p' "$0" >&2; exit 2 ;;
    esac
done

name=openbao-drill port=18200
tag=${OPENBAO_TAG:-$(sed -n 's/^ *tag: "\(.*\)"/\1/p' "$here/openbao.yaml")}
# paths DR depends on: kopia repo password + backends, talos secrets
must_exist="k8s/appl-kopiur/kopia k8s/appl-kopia-repl/webdav-syno-nuss-roy
k8s/appl-kopia-repl/webdav-syno-coeuve k8s/appl-kopia-repl/backblaze-s3 iac/talos/config"

work=$(mktemp -d)
cleanup() {
    [ -n "$keep" ] || { podman rm -f "$name" >/dev/null 2>&1; podman volume rm -f "$name" >/dev/null 2>&1; }
    rm -rf "$work"
}
trap cleanup EXIT INT TERM
log() { printf '\033[1m==> %s\033[0m\n' "$*" >&2; }

if [ -n "$file" ]; then
    cp "$file" "$work/openbao.snap"
else
    src=openbao-raft@appl-openbao:/stream/openbao.snap
    snaps=$("$here/../kopiur/kopia.sh" "$repo" snapshot list "$src" --json)
    snap=$(echo "$snaps" | jq -e --arg id "$snap_id" \
        'if $id == "" then sort_by(.startTime) | last else .[] | select(.id == $id) end') ||
        { echo "restore-drill: snapshot '$snap_id' not found in $repo" >&2; exit 1; }
    log "snapshot $(echo "$snap" | jq -r '"\(.id) from \(.startTime)"') ($repo)"
    "$here/../kopiur/kopia.sh" "$repo" show "$(echo "$snap" | jq -r .rootEntry.obj)/openbao.snap" >"$work/openbao.snap"
fi
log "snapshot file: $(wc -c <"$work/openbao.snap") bytes"

# same node_id as prod, so the restored raft config matches this node
cat >"$work/config.hcl" <<EOF
ui = false
disable_mlock = true
api_addr = "http://127.0.0.1:8200"
cluster_addr = "http://127.0.0.1:8201"
listener "tcp" {
  address = "0.0.0.0:8200"
  tls_disable = 1
  # generate-root with the unseal key, see below (off by default since 2.x)
  disable_unauthed_generate_root_endpoints = false
}
storage "raft" {
  path = "/openbao/data"
  node_id = "openbao-0"
}
EOF

log "starting openbao $tag"
podman rm -f "$name" >/dev/null 2>&1 || true
podman volume rm -f "$name" >/dev/null 2>&1 || true
podman run -d --name "$name" -p "127.0.0.1:$port:8200" \
    -v "$work/config.hcl:/drill.hcl:ro,Z" -v "$name:/openbao/data" \
    --entrypoint bao "quay.io/openbao/openbao:$tag" server -config=/drill.hcl >/dev/null

export BAO_ADDR=http://127.0.0.1:$port
unset BAO_TOKEN
# don't send the prod token from ~/.openbao-token: unauthed endpoints 403 on it
echo 'token_helper = "/usr/bin/true"' >"$work/bao.hcl"
export BAO_CONFIG_PATH=$work/bao.hcl
wait_api() {
    for _ in $(seq 30); do
        rc=0; bao status >/dev/null 2>&1 || rc=$?
        [ "$rc" -eq 0 ] || [ "$rc" -eq 2 ] && return
        sleep 1
    done
    podman logs "$name" >&2; exit 1
}
wait_api
# keys go through stdin, never argv
unseal() { jq -n --arg key "$1" '{$key}' | bao write sys/unseal - >/dev/null; }

# a fresh throwaway cluster, only there to receive the snapshot
log "init throwaway cluster"
init=$(bao operator init -key-shares=1 -key-threshold=1 -format=json)
unseal "$(echo "$init" | jq -r '.unseal_keys_b64[0]')"
BAO_TOKEN=$(echo "$init" | jq -r .root_token) bao operator raft snapshot restore -force "$work/openbao.snap"
log "snapshot restored"

# restart: the cold unseal with the production key is what the drill proves
podman restart "$name" >/dev/null
wait_api
key=${OPENBAO_UNSEAL_KEY:-}
if [ -z "$key" ]; then
    printf 'production unseal key: ' >&2
    stty -echo; read -r key; stty echo; echo >&2
fi
unseal "$key"
bao status -format=json | jq -e '.sealed == false' >/dev/null ||
    { echo "restore-drill: still sealed, wrong unseal key?" >&2; exit 1; }
log "unsealed with the production key"

# root token from the unseal key alone: works even if the Bitwarden one is stale
# raw API: `bao operator generate-root` uses sys/generate-root-token, which needs a token
attempt=$(bao write -format=json -f sys/generate-root/attempt)
enc=$(echo "$attempt" | jq --arg key "$key" '{$key, nonce: .data.nonce}' |
    bao write -format=json sys/generate-root/update - | jq -r .data.encoded_token)
# token = base64(encoded) XOR otp
BAO_TOKEN=$(printf '%s\n%s\n' "$enc" "$(echo "$attempt" | jq -r .data.otp)" | python3 -Ic '
import base64, sys
e, o = sys.stdin.read().split()
print(bytes(a ^ b for a, b in zip(base64.b64decode(e + "=" * (-len(e) % 4)), o.encode())).decode())')
export BAO_TOKEN
key=
log "generated a root token"

bao secrets list
count() { # count KV v2 secrets under secret/$1
    bao kv list -format=json "secret/$1" 2>/dev/null | jq -r '.[]' | while read -r k; do
        case $k in */) count "$1$k" ;; *) echo x ;; esac
    done
}
log "$(count "" | wc -l) secrets under secret/"

fail=0
for p in $must_exist; do
    if m=$(bao kv metadata get -format=json "secret/$p" 2>/dev/null); then
        printf '  ok       %-45s updated %s\n' "$p" "$(echo "$m" | jq -r .data.updated_time)"
    else
        printf '  MISSING  %s\n' "$p"; fail=1
    fi
done
[ "$fail" -eq 0 ] || { echo "restore-drill: FAILED" >&2; exit 1; }
log "drill passed"
if [ -n "$keep" ]; then
    log "container kept, remove with: podman rm -f $name && podman volume rm $name"
    echo "export BAO_ADDR=$BAO_ADDR BAO_TOKEN=$BAO_TOKEN"
else
    bao token revoke -self >/dev/null
fi
