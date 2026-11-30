# TODO

Things to look at later. Tick and delete when done.

## Backups (kopiur)

- [ ] **Restore test**: start with pocket-id (small, critical, SQLite). Then
      consider kopiur's `verification.deep` (scheduled restore of the latest
      snapshot into a throwaway volume) for the small, critical volumes.
- [ ] **rustdesk** (`appl-rustdesk`): not backed up. It runs on the edge node
      (OCI VPS, no CNI, hostNetwork only), where a regular mover pod can't run.
      The PVC should hold the server keypair: losing it means re-keying clients.
- [ ] **fw-laptop sync** (`appl-kopia-repl`): **failing since 2026-11-12**
      (last success). Still a hand-written `kopia repository sync-to`
      CronJob; could become a kopiur `RepositoryReplication`.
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
- [ ] **Persistent kopiur caches** (`kopiur-cache-immich-backup`, 3×
      `kopiur-cache-kopia-nas`) stay on `longhorn-2-replicas`: a reset would
      move them to `longhorn-cache` (1 replica) but costs one cold run (~14 min
      for immich). Optional; a reset leaves a Released PV (Retain) to delete.
- [ ] **Velero VolumeSnapshots** left in `velero` and app namespaces (18:0x,
      Jun–Nov): delete with the Velero removal.

## Cleanup

- [ ] **Velero**: schedules are gone; remove `infra/velero/`, the
      `backup.velero.io/backup-volumes` annotations, the singular
      `velero.io/exclude-from-backup` labels (metrics), and renovate rules.
- [ ] **Old backup storage**: all old backup jobs are removed. Delete these
      once kopiur has enough history (a few weeks), or keep as a frozen
      archive. Repo paths in OpenBao are `KOPIA_REPO_PATH` values.
  - [ ] Backblaze `velero-planchettes` (eu-central-003): Velero
  - [ ] Exoscale `velero-planchettes` (ch-dk-2): Velero
  - [ ] Backblaze `immich-backup-planchettes`: legacy immich kopia repo,
        prefix from `k8s/appl-n8r/immich/kopia`. Check nothing else lives in
        that bucket; kopiur uses `kopia-planchettes`.
  - [ ] syno-coeuve: legacy immich kopia repo (old `immich-backup-coeuve`
        job, same path `k8s/appl-n8r/immich/kopia`), if still there
  - [ ] syno-nuss-roy + syno-coeuve: paperless kopia repos, path from
        `k8s/appl-n8r/paperless-ngx/kopia`
  - [ ] syno-nuss-roy + syno-coeuve: OpenBao raft repos, path `openbao-backup`
  - [ ] Cloudflare R2 `mariadb-backup`: MariaDB restic repo
- [ ] **Unused OpenBao KV paths**, after the storage above is gone:
      `k8s/appl-n8r/immich/kopia`, `k8s/appl-n8r/paperless-ngx/kopia`,
      `k8s/appl-openbao/kopia`, `k8s/appl-mariadb/restic-credentials`,
      `k8s/appl-mariadb/mariadb-backup-credentials`, `k8s/velero/*` (with
      Velero), and the `backup` key in `k8s/appl-mariadb/mariadb-passwords`.
      Keep `k8s/appl-kopia-repl/*`: kopiur and the fw-laptop sync use them.
- [ ] **`seafile-shared` PVC**: frozen pre-migration copy, delete once the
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
