# kopiur backups

| What | Repo (`infra/kopiur/`) | Replicas | Policies |
|---|---|---|---|
| Longhorn PVCs | `kopia-main` (syno-nuss-roy) | Backblaze, syno-coeuve | `kopia-main` in `<namespace>/kopiur.yaml` |
| NAS folders (seafile, s3, music) | `kopia-nas` (Backblaze) | syno-coeuve | `kopia-nas` in `appl-seafile/`, `appl-s3/`, `appl-n8r/kopiur.yaml` |
| immich | `immich-backup` (Backblaze, own repo) | syno-coeuve | `appl-n8r/immich/kopiur.yaml` |
| Postgres, MariaDB (hourly SQL dumps) | `kopia-main` | Backblaze, syno-coeuve | `appl-postgres/`, `appl-mariadb/kopiur.yaml` |

Database PVCs are skipped (or not in a backed-up namespace): file copies of a
live DB aren't reliable. The dumps use `stream` sources, which need the
`kopiur.home-operations.com/stream-exec-movers: "true"` namespace annotation.

kopiur refuses cross-namespace PVC selectors (a mover can only mount PVCs in
its own namespace), so every namespace carries its own identical
`kopiur.yaml`. Some live in the private-k8s-workloads repo (ajoverts,
composteuse, ferme-roy, zaco).

## Adding a namespace

1. Copy any `workloads/appl-*/kopiur.yaml`, change the two `namespace:` fields.
2. Annotate the namespace with
   `kopiur.home-operations.com/privileged-movers: "true"`: movers run as
   root with `DAC_OVERRIDE` (read-only), which baseline Pod Security admits.

## Skipping a PVC

Label it `backup.n8r.ch/skip: "true"` (bjw-s app-template: `persistence.<name>.labels`).
StatefulSet `volumeClaimTemplates` labels are immutable: for those, add a
selector expression in that namespace's `kopiur.yaml` instead.

## Restoring a single database from a dump

Each dump is one file with every database. To replay just one:
`mariadb --one-database <db> < mariadb.sql`; for Postgres, cut the
`\connect <db>` section out of `postgres.sql`.

Open items: see `TODO.md` at the repo root.
