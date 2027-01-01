docker-backup
=============
Simple utility for backing up a Docker data container (optionally to s3).

Fork from: https://github.com/boombatower/docker-backup

## Scope

This image backs up and restores mounted Docker data volumes as `.tar.xz` archives. It does not discover Compose projects, stop or start application containers, or perform MySQL/PostgreSQL SQL dumps. Those operations belong to the calling script or administrator.

The examples below use `akira345/docker-backup:latest` and a data volume mounted at `/data`. Adjust the volume and mount point for your application. No Docker socket mount is required.

## Usage

```text
backup.sh backup|restore [filename]
```

- `filename` defaults to `backup.tar.xz` and must be a basename ending in `.tar.xz` (no directory separators).
- `/backup` is the fixed archive directory inside the backup container. Bind-mount a host directory there.
- `TAR_OPTS` is optional and accepts simple whitespace-separated tar options.
- Backup volume detection uses `/proc/mounts` and considers mounts whose device begins with `/dev/`, excluding `/backup` and Docker's standard `/etc/hosts`, `/etc/hostname`, and `/etc/resolv.conf` mounts. Verify that your intended mount appears in the output.
- An existing archive is not overwritten by `backup`. Backups are written to a temporary file, checked with `xz -t` and `tar -tf`, and published only after those checks pass.
- `restore` checks the archive before extracting it under `/`. It can overwrite files in the target volume. Restore only trusted archives into the intended target.

## Back up a data volume

For a consistent filesystem-level backup, stop the application writing to the volume first. The following example uses a Compose service named `sample` with a named volume mounted at `/data`:

```bash
# Run in the Compose project directory.
docker compose stop sample

# The service container must still exist (do not use down).
container_id="$(docker compose ps -a -q sample)"
mkdir -p backup

docker run --rm --network none   --volumes-from "${container_id}:ro"   -v "$(pwd)/backup:/backup"   akira345/docker-backup:latest   backup sample.tar.xz

# Check the result before restarting the application.
xz -t backup/sample.tar.xz
tar -tf backup/sample.tar.xz

docker compose start sample
```

**Important:** If any backup command fails, still restart the service as appropriate. For unattended backups, use a wrapper with an exit trap that restores the previous running state. Do not copy this interactive sequence into cron without failure handling.

The image refuses to overwrite `sample.tar.xz`. A calling script can create the archive in an isolated temporary directory mounted as `/backup` and publish it to the normal backup directory only after verification and successful service recovery.

## Restore to a separate test volume

This example restores the archive to a **new** named volume, leaving the original application volume untouched. Run it from the Compose project directory after the backup above:

```bash
docker volume create sample-restore-test

docker run --rm --network none   -v sample-restore-test:/data   -v "$(pwd)/backup:/backup:ro"   akira345/docker-backup:latest   restore sample.tar.xz

# Inspect the restored files without modifying them.
docker run --rm   -v sample-restore-test:/data:ro   alpine:3.21   ls -la /data
```

**Mount paths matter:** the archive stores paths such as `data/example.txt`. The destination volume must be mounted at the matching path (`/data`) when restoring. For a real recovery, stop writers and confirm the target volume before running `restore`.

## Verification and limitations

- A successful command and readable archive do not by themselves guarantee application-level consistency. Test restoration and verify application data.
- If no eligible volumes are detected, `backup` exits with an error rather than reporting success.
- The archive's existence and tar/xz checks do not prove that every intended volume was included. Review `Volumes detected:` in the output.
- This image is a filesystem archive utility, not a database-aware backup system. Use `mysqldump` or `pg_dumpall` separately for running database services, and test SQL restoration independently.
- The Docker Compose V2 backup wrapper can manage service enumeration, database selection, temporary publication, error logs, and service restarts without changing this standalone image.
