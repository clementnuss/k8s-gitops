# kopiur backups

| What | Repo (`infra/kopiur/`) | Replicas | Policies |
|---|---|---|---|
| Longhorn PVCs | `kopia-main` (syno-nuss-roy) | Backblaze, syno-coeuve | `kopia-main` in `<namespace>/kopiur.yaml` |
| NAS folders (seafile, s3, music) | `kopia-nas` (Backblaze) | syno-coeuve | `kopia-nas` in `appl-seafile/`, `appl-s3/`, `appl-n8r/kopiur.yaml` |
| immich | `immich-backup` (Backblaze, own repo) | syno-coeuve | `appl-n8r/immich/kopiur.yaml`, replication in `immich.yaml` |
| Postgres, MariaDB (hourly SQL dumps) | `kopia-main` | Backblaze, syno-coeuve | `appl-postgres/`, `appl-mariadb/kopiur.yaml` |
| rustdesk (tar of `/root`, exec'd from the edge node) | `kopia-main` | Backblaze, syno-coeuve | `appl-rustdesk/kopiur.yaml` |
| fw-laptop (the laptop's own kopia repo) | `fw-laptop` (syno-nuss-roy, read-only) | syno-coeuve | `fw-laptop.yaml` |

Metrics: scraped via [`vmservicescrape.yaml`](vmservicescrape.yaml). Alerts (Telegram, via vmalert +
VMAlertmanager): `workloads/metrics/alerting/kopiur-rules.yaml`.

Database PVCs are skipped (or not in a backed-up namespace): file copies of a
live DB aren't reliable. The dumps use `stream` sources, which need the
`kopiur.home-operations.com/stream-exec-movers: "true"` namespace annotation.

kopiur refuses cross-namespace PVC selectors (a mover can only mount PVCs in
its own namespace), so every namespace carries its own identical
`kopiur.yaml`. Some live in the private-k8s-workloads repo (ajoverts,
composteuse, ferme-roy, zaco).

## Verification

Monthly (first Sunday), on one canary policy per repo: `openbao-raft`
(kopia-main), `appl-seafile/kopia-nas`, `immich-backup`. Each verify lists the
whole repo (~10 min on kopia-main over WebDAV) and races with hourly dumps, so
adding it to every policy multiplies the cost for little extra coverage.

## Adding a namespace

1. Copy any `workloads/appl-*/kopiur.yaml`, change the two `namespace:` fields.
2. Annotate the namespace with
   `kopiur.home-operations.com/privileged-movers: "true"`: movers run as
   root with `DAC_OVERRIDE` (read-only), which baseline Pod Security admits.

## Skipping a PVC

Label it `backup.n8r.ch/skip: "true"` (bjw-s app-template: `persistence.<name>.labels`).
StatefulSet `volumeClaimTemplates` labels are immutable: for those, add a
selector expression in that namespace's `kopiur.yaml` instead.

## Browsing a whole repository from the laptop

`kubectl kopiur browse` opens one snapshot. To see every policy's snapshots,
use [`kopia.sh`](kopia.sh): a read-only local kopia, one config per repo in
`~/.local/state/kopiur/` (the laptop's own kopia repo is untouched). The first
connect reads the backend from the live kopiur objects and the secrets from
OpenBao (`bao login` first); after that it works without the cluster.

```sh
infra/kopiur/kopia.sh                                   # list repos and replications
infra/kopiur/kopia.sh kopia-main                        # snapshot list --all
infra/kopiur/kopia.sh kopia-main mount all ~/mnt/kopia-main
infra/kopiur/kopia.sh kopia-nas server start --ui --readonly --insecure --without-password
infra/kopiur/kopia.sh kopia-main-to-backblaze           # the replica, if the NAS is down
```

Connecting for the first time with the cluster down needs the secrets from
Bitwarden instead (see the DR item in `TODO.md`).

## Restoring a single database from a dump

Each dump is one file holding every database. A `Restore` with a
`streamExec` target pipes it from the repo into a client in the DB pod, which
replays only the database you name. Not yet exercised: test it on a throwaway
database first.

1. Scale the app down, so it doesn't write mid-restore.
2. Apply one of the `Restore`s below (edit the database name; set `asOf` to
   just before the mistake, or drop it for the latest dump).
3. Watch `kubectl -n <ns> get restores.kopiur.home-operations.com`, then
   delete the `Restore` and scale the app back up.

### MariaDB

`--one-database` replays only that database: each table is dropped and
recreated from the dump.

```yaml
apiVersion: kopiur.home-operations.com/v1alpha1
kind: Restore
metadata:
  name: restore-invoiceninja-n8r
  namespace: appl-mariadb
spec:
  source:
    fromPolicy:
      name: mariadb-dump
      asOf: "2026-11-28T14:00:00+01:00"  # newest dump at or before; omit for latest
  target:
    streamExec:
      fileName: mariadb.sql
      workloadExec:
        podSelector:
          matchLabels:
            app.kubernetes.io/name: mariadb
            k8s.mariadb.com/role: primary
        container: mariadb
        command:
          - sh
          - -ec
          - exec mariadb -uroot -p"$MARIADB_ROOT_PASSWORD" --one-database invoiceninja-n8r
```

### Postgres

`pg_dumpall` has no per-database replay: the section of one database (from its
`-- Database "<db>" dump` header to the next) recreates it with
`CREATE DATABASE`, so drop it first:

```bash
kubectl -n appl-postgres exec postgres-cnpg-1 -c postgres -- \
  psql -c 'DROP DATABASE goatcounter WITH (FORCE)'
```

```yaml
apiVersion: kopiur.home-operations.com/v1alpha1
kind: Restore
metadata:
  name: restore-goatcounter
  namespace: appl-postgres
spec:
  source:
    fromPolicy:
      name: postgres-dump
      asOf: "2026-11-28T14:00:00+01:00"  # newest dump at or before; omit for latest
  target:
    streamExec:
      fileName: postgres.sql
      workloadExec:
        podSelector:
          matchLabels:
            cnpg.io/cluster: postgres-cnpg
            cnpg.io/instanceRole: primary
        container: postgres
        command:
          - sh
          - -ec
          - >-
            awk -v db=goatcounter '/^-- Database "/ { p = ($0 == "-- Database \"" db "\" dump") } p'
            | psql -v ON_ERROR_STOP=1 -d postgres
```

## Synology WebDAV gotchas

- **409 Conflict**: the parent folder of a new repo or replica must exist.
  Create it in File Station first.
- **500 on every write**: the `DavLockDB` directory is root-only, but httpd
  workers also run as the WebDAV user. The fix may not survive a DSM or
  package update:
  ```sh
  sudo chmod 777 /var/packages/WebDAVServer/target/var/run/httpd/
  sudo chmod 666 /var/packages/WebDAVServer/target/var/run/httpd/DavLock.*
  sudo synopkg restart WebDAVServer
  ```
  Sudden 500s after it worked: restart WebDAV Server first.

Open items: see `TODO.md` at the repo root.
