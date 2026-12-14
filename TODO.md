# TODO

Things to look at later. Tick and delete when done.

## Backups (kopiur)

- [ ] **Restore test**: start with pocket-id (small, critical, SQLite). Then
      consider kopiur's `verification.deep` (scheduled restore of the latest
      snapshot into a throwaway volume) for the small, critical volumes.
- [ ] **rustdesk** (`appl-rustdesk`): not backed up. It runs on the edge node
      (OCI VPS, no CNI, hostNetwork only), where a regular mover pod can't run.
      The PVC should hold the server keypair: losing it means re-keying clients.
- [ ] **Replicas only grow**: `RepositoryReplication` syncs additively (no
      `sync.deleteExtra`), so blobs pruned by source maintenance stay on
      Backblaze/coeuve forever. `deleteExtra: true` makes exact mirrors, but
      a deletion or corruption at the source then reaches the replicas on
      the next sync. Decide once replica size matters.
- [ ] **pocket-id export stream** (optional): hourly `pocket-id export -p -`
      if losing up to a day of changes becomes a concern.
- [ ] **Non-root workloads**: movers run as root because volumes mix owners.
      Moving apps to non-root (paperless, pocket-id, vmstorage first) would
      allow non-root movers (`inheritSecurityContextFrom.pvcConsumer`).

## Storage (Longhorn)

- [ ] **Drop 3-replica volumes**: patch the 10 live `longhorn-3-replicas`
      volumes to 2 (`kubectl -n longhorn-system patch volumes.longhorn.io <pv>
      --type merge -p '{"spec":{"numberOfReplicas":2}}'`, online). Then point
      CNPG/MariaDB manifests at `longhorn-2-replicas`; openbao, vmstorage, emqx,
      invoiceninja-public keep the name (immutable StatefulSet/Helm PVC
      fields). Delete the class once nothing references it.
- [ ] **Released app-data PVs** (Retain): `appl-rustdesk/rustdesk`,
      `appl-forgejo/gitea-shared-storage`, `appl-bandito/bandito-data`. Likely
      copies from recreated PVCs: inspect, then delete PV + Longhorn volume.

## Cleanup

- [x] **Velero CRDs**: once Flux has pruned the `velero` namespace and
      HelmRelease, `kubectl get crd -o name | grep velero.io | xargs kubectl
      delete` (installed by the chart's CRD job, so Helm leaves them).
- [x] **Old backup storage**: all old backup jobs are removed. Delete these
      once kopiur has enough history (a few weeks), or keep as a frozen
      archive. Repo paths in OpenBao are `KOPIA_REPO_PATH` values.
  - [x] Backblaze `velero-planchettes` (eu-central-003): Velero
  - [x] Exoscale `velero-planchettes` (ch-dk-2): Velero
  - [x] Backblaze `immich-backup-planchettes`: legacy immich kopia repo,
        prefix from `k8s/appl-n8r/immich/kopia`. Check nothing else lives in
        that bucket; kopiur uses `kopia-planchettes`.
  - [x] syno-coeuve: legacy immich kopia repo (old `immich-backup-coeuve`
        job, same path `k8s/appl-n8r/immich/kopia`), if still there
  - [x] syno-nuss-roy + syno-coeuve: paperless kopia repos, path from
        `k8s/appl-n8r/paperless-ngx/kopia`
  - [x] syno-nuss-roy + syno-coeuve: OpenBao raft repos, path `openbao-backup`
  - [x] Cloudflare R2 `mariadb-backup`: MariaDB restic repo
- [x] **Unused OpenBao KV paths**, after the storage above is gone:
      `k8s/appl-n8r/immich/kopia`, `k8s/appl-n8r/paperless-ngx/kopia`,
      `k8s/appl-openbao/kopia`, `k8s/appl-mariadb/restic-credentials`,
      `k8s/appl-mariadb/mariadb-backup-credentials`, `k8s/velero/*` (with
      Velero), and the `backup` key in `k8s/appl-mariadb/mariadb-passwords`.
      Keep `k8s/appl-kopia-repl/*`: kopiur uses them.
- [x] **`seafile-shared` PVC**: frozen pre-migration copy, delete once the
      seafile NFS setup is confirmed.

## OpenBao

- [ ] **Apply the iac change** (`iac/openbao`: `tofu apply`): the
      `bao-snapshot` role now only binds SA `openbao` (SA `bao-snapshot` was
      removed with the legacy CronJob).
- [ ] **DR secrets outside the cluster**: Bitwarden must hold `kopia-main`'s
      password (`k8s/appl-kopiur/kopia`) and the NAS/Backblaze creds, or
      OpenBao can't be restored from its own backup.
- [ ] **Check root token validity**: `bao token lookup` with it; a root token
      from `bao operator init` normally shows `ttl 0s` / no `expire_time`
      (never expires, unless revoked).
- [ ] **Unseal key**: 1-of-1 Shamir, auto-unsealed by a `postStart` hook from
      the in-cluster Secret `openbao-unseal-key`. Shares don't expire, they
      only change on `bao operator rotate`. Check Bitwarden has the current one.
- [ ] **Break-glass path**: port-forward + root token bypasses the
      ingress/oauth2-proxy and Dex. Check it works without pocket-id
      (pocket-id's `ENCRYPTION_KEY` lives in OpenBao: restoring one needs the
      other).

## Alerting

- [ ] **Telegram secret**: create OpenBao `k8s/metrics/alertmanager-telegram`
      with `bot_token` and `chat_id` (numeric), or VMAlertmanager has no config.
- [ ] **Grafana alerts → vmalert**: move the remaining Grafana alert rules
      (ingress/cluster-down ones included) to VMRules, then disable
      `unified_alerting` in Grafana. Keep one alert that fires from outside the
      cluster: vmalert can't report its own cluster's death.

## New apps

- [ ] **[delistd](https://github.com/drumandbytes/delistd)**: self-hosted data
      broker removal (GDPR/CCPA requests sent from your own mailbox, web UI,
      scheduler). Image `ghcr.io/drumandbytes/delistd`.
