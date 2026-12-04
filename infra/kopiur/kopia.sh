#!/bin/sh
# Local, read-only kopia on a kopiur repository or replication target: connects
# on first use, then runs `kopia <args>` (default: snapshot list --all).
# Backend and secret paths come from the live kopiur and ExternalSecret
# objects, values from OpenBao (`bao login` first). Once connected, no cluster
# needed. One config per repo in $XDG_STATE_HOME/kopiur: the laptop's own kopia
# stays untouched, and kopia-backup (snapshots ~/.config) never sees it.
#
# usage: kopia.sh                          list repositories and replications
#        kopia.sh [--write] <name> [kopia args...]
#   --write: separate, writable connection (e.g. snapshot delete), else read-only
#   e.g. kopia.sh kopia-main mount all ~/mnt/kopia-main
#        kopia.sh kopia-main-to-backblaze server start --ui --readonly --insecure --without-password
set -eu

kinds=clusterrepositories,repositories,repositoryreplications
objects() { kubectl get "$(echo "$kinds" | sed 's/[a-z]*/&.kopiur.home-operations.com/g')" -A -o json; }

if [ $# -eq 0 ]; then
    objects | jq -r '.items[] | "\(.metadata.name)\t\(.kind)"' | column -t
    exit
fi
mode=--readonly suffix=
[ "$1" = --write ] && { mode=--no-readonly suffix=.rw; shift; }
name=$1
shift

dir=${XDG_STATE_HOME:-$HOME/.local/state}/kopiur
export KOPIA_CONFIG_PATH=$dir/$name$suffix.config

# bao_env <namespace> <externalsecret> [secret key]: prints `export VAR=...`
# lines for what the ExternalSecret renders (its template, or one plain key)
bao_env() {
    es=$(kubectl get externalsecret -n "$1" "$2" -o json)
    store=$(echo "$es" | jq -r .spec.secretStoreRef.name)
    mount=$(kubectl get clustersecretstore "$store" -o jsonpath='{.spec.provider.vault.path}')
    data=$(bao kv get -format=json "$mount/$(echo "$es" | jq -r '.spec.dataFrom[0].extract.key')")
    jq -rn --argjson es "$es" --argjson d "$data" --arg key "${3:-}" '
        ($es.spec.target.template.data // {($key): "{{ .\($key) }}"})
        | to_entries[]
        | "export \(.key)=\($d.data.data[.value | capture("\\.(?<k>\\w+)").k] | @sh)"'
}

connect() {
    all=$(objects)
    obj=$(echo "$all" | jq -e --arg n "$name" '[.items[] | select(.metadata.name == $n)][0] // empty') ||
        { echo "kopia.sh: no repository or replication '$name' (run without args to list)" >&2; exit 2; }
    ns=$(echo "$obj" | jq -r '.metadata.namespace // ""')
    # a replication target shares its source's password
    repo=$(echo "$all" | jq --argjson o "$obj" '
        if $o.spec.sourceRef then [.items[] | select(.kind == ($o.spec.sourceRef.kind // "Repository")
            and .metadata.name == $o.spec.sourceRef.name
            and (.kind == "ClusterRepository"
                or .metadata.namespace == ($o.spec.sourceRef.namespace // $o.metadata.namespace)))][0]
        else $o end')
    backend=$(echo "$obj" | jq '.spec.backend // .spec.destination')
    type=$(echo "$backend" | jq -r 'del(.[].auth) | keys[0]')

    pw=$(echo "$repo" | jq -r .spec.encryption.passwordSecretRef)
    creds=$(echo "$backend" | jq -r '.[].auth.secretRef')
    # plain assignments, so set -e catches a failed lookup
    env_pw=$(bao_env "$(echo "$pw" | jq -r --arg ns "$(echo "$repo" | jq -r '.metadata.namespace // ""')" '.namespace // $ns')" \
        "$(echo "$pw" | jq -r .name)" "$(echo "$pw" | jq -r .key)")
    env_creds=$(bao_env "$(echo "$creds" | jq -r --arg ns "$ns" '.namespace // $ns')" \
        "$(echo "$creds" | jq -r .name)")
    eval "$env_pw
$env_creds"

    mkdir -p "$dir" && chmod 700 "$dir"
    case $type in
    webDav) set -- webdav --url="$(echo "$backend" | jq -r .webDav.url)" ;;
    s3) set -- s3 $(echo "$backend" | jq -r '.s3 | "--bucket=\(.bucket)",
            (.prefix // empty | "--prefix=\(.)"), (.endpoint // empty | "--endpoint=\(.)"),
            (.region // empty | "--region=\(.)")') ;;
    *) echo "kopia.sh: backend '$type' not supported" >&2; exit 1 ;;
    esac
    kopia repository connect "$@" "$mode" --description="kopiur $name"
}

kopia repository status >/dev/null 2>&1 || connect

[ $# -gt 0 ] || set -- snapshot list --all
exec kopia "$@"
