# TODO

Things to look at later. Tick and delete when done.

## Backups (kopiur)

- [ ] **Restore test**: start with pocket-id (small, critical, SQLite). Then
      consider kopiur's `verification.deep` (scheduled restore of the latest
      snapshot into a throwaway volume) for the small, critical volumes.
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

- [ ] **Apply the iac change** (`iac/openbao`: `tofu apply`): binds the
      `bao-snapshot` role to SA `openbao`, which the kopiur raft-snapshot
      stream (`infra/appl-openbao/kopiur.yaml`) needs to log in.
- [ ] **Remove the legacy snapshot CronJob** (`snapshot-cronjob.yaml`, its
      ExternalSecrets and SA) once the kopiur stream has a few days of history.
      Keep or delete its NAS repos (`k8s/appl-openbao/kopia`).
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
