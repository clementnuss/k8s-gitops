# TODO

Things to look at later. Tick and delete when done.

## Backups (kopiur)

- [ ] **Commit the Postgres dump policy**: `workloads/appl-postgres/kopiur.yaml`
      and the namespace annotation. Postgres has no backup until it lands.
- [ ] **Drop `authentik_n8r`** (database + role, unused) once the first
      Postgres dump has succeeded.
- [ ] **Restore test**: start with pocket-id (small, critical, SQLite).
- [ ] **rustdesk** (`appl-rustdesk`): not backed up. It runs on the edge node
      (OCI VPS, no CNI, hostNetwork only), where a regular mover pod can't run.
      The PVC should hold the server keypair: losing it means re-keying clients.
- [ ] **fw-laptop sync** (`appl-kopia-repl`): still a hand-written
      `kopia repository sync-to` CronJob. Could become a kopiur
      `RepositoryReplication`.
- [ ] **pocket-id export stream** (optional): hourly `pocket-id export -p -`
      if losing up to a day of changes becomes a concern.
- [ ] **Non-root workloads**: movers run as root because volumes mix owners.
      Moving apps to non-root (paperless, pocket-id, vmstorage first) would
      allow non-root movers (`inheritSecurityContextFrom.pvcConsumer`).

## Cleanup

- [ ] **Velero**: schedules are gone; remove `infra/velero/`, the
      `backup.velero.io/backup-volumes` annotations, the singular
      `velero.io/exclude-from-backup` labels (metrics), and renovate rules.
- [ ] **Old backup storage**, once kopiur history is long enough:
  - [ ] `velero-planchettes` buckets (Backblaze, Exoscale)
  - [ ] legacy immich kopia repo (Backblaze)
  - [ ] paperless kopia repos (syno-nuss-roy, syno-coeuve)
  - [ ] MariaDB restic repo (Cloudflare R2 bucket `mariadb-backup`)
- [ ] **`seafile-shared` PVC**: frozen pre-migration copy, delete once the
      seafile NFS setup is confirmed.

## OpenBao

- [ ] **Check root token validity**: `bao token lookup` with it; a root token
      from `bao operator init` normally shows `ttl 0s` / no `expire_time`
      (never expires, unless revoked).
- [ ] **Unseal key**: Shamir 1-of-1, no auto-unseal, so every openbao-0
      restart needs a manual unseal. Shares don't expire, they only change on
      `bao operator rekey`. Make sure it's stored somewhere that doesn't
      depend on the cluster.
- [ ] **Break-glass path**: logging into OpenBao must not require pocket-id
      (pocket-id's `ENCRYPTION_KEY` lives in OpenBao: restoring one needs the
      other).
