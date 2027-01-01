#!/bin/bash
set -Eeuo pipefail

# Usage: backup.sh backup|restore|verify [filename]
# - filename: backup.tar.xz
# TAR_OPTS: optional simple whitespace-separated tar options

usage() {
    echo "Usage: $0 backup|restore|verify [filename]" >&2
    exit 2
}
error() {
    echo "ERROR: $*" >&2
    exit 1
}

if (( $# < 1 || $# > 2 )); then usage; fi
action="$1"
filename="${2:-backup.tar.xz}"
if [[ -z "$filename" || "$filename" == "." || "$filename" == ".." ||
      "$filename" == */* || "$filename" != *.tar.xz ]]; then
    error "Invalid archive filename: $filename"
fi
archive="/backup/$filename"
[[ -d /backup ]] || error "/backup directory does not exist"

tar_opts=()
if [[ -n "${TAR_OPTS:-}" ]]; then
    read -r -a tar_opts <<< "$TAR_OPTS"
fi

tmpfile=""
cleanup() {
    if [[ -n "$tmpfile" && -e "$tmpfile" ]]; then
        rm -f -- "$tmpfile"
    fi
}
trap cleanup EXIT

verify_archive() {
    local file="$1"
    [[ -s "$file" ]] || error "Archive does not exist or is empty: $file"
    xz -t -- "$file" || error "XZ integrity check failed: $file"
    tar -tf "$file" >/dev/null || error "Tar integrity check failed: $file"
}

detect_volumes() {
    volumes=()
    local device mountpoint fstype options rest

    while read -r device mountpoint fstype options rest; do
        # Skip the container root filesystem and non-data/system mounts.
        case "$mountpoint" in
            /|/backup|/backup/*|/proc|/proc/*|/sys|/sys/*|/dev|/dev/*|\
            /run|/run/*|/etc|/etc/*)
                continue
                ;;
        esac

        # Only directory mount points can be archived by this utility.
        [[ -d "$mountpoint" ]] || continue

        # Ignore virtual filesystems even if mounted outside standard paths.
        case "$fstype" in
            proc|sysfs|devpts|devtmpfs|tmpfs|cgroup|cgroup2|mqueue|securityfs|debugfs|tracefs|pstore|bpf|autofs|overlay)
                continue
                ;;
        esac

        volumes+=("$mountpoint")
    done </proc/mounts
}

case "$action" in
    backup)
        [[ ! -e "$archive" ]] || error "Archive already exists: $archive"
        detect_volumes
        (( ${#volumes[@]} > 0 )) || error "No volumes were detected"
        echo "Volumes detected: ${volumes[*]}"
        echo "Creating archive..."
        tmpfile="$(mktemp "${archive}.tmp.XXXXXXXX")" || error "Failed to create temporary archive"
        tar --create --recursion --xz \
            "${tar_opts[@]}" \
            --file "$tmpfile" \
            --one-file-system \
            -- "${volumes[@]}"
        verify_archive "$tmpfile"
        ln -- "$tmpfile" "$archive" || error "Failed to publish archive"
        rm -f -- "$tmpfile"
        tmpfile=""
        echo "Written to $archive"
        ;;
    verify)
        echo "Validating archive..."
        verify_archive "$archive"
        echo "Archive verified: $archive"
        ;;
    restore)
        echo "Validating archive..."
        verify_archive "$archive"
        echo "Restoring from $archive"
        tar --extract --preserve-permissions \
            "${tar_opts[@]}" \
            --file "$archive" \
            -C /
        echo "Restore completed"
        ;;
    *) usage ;;
esac
