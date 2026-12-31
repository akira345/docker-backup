#!/bin/bash
set -Eeuo pipefail

# Usage: backup.sh backup|restore [filename]
# - filename: backup.tar.xz
# Environment variables:
#   TAR_OPTS: optional tar arguments (simple whitespace-separated options)

usage() {
    echo "Usage: $0 backup|restore [filename]" >&2
    exit 2
}

error() {
    echo "ERROR: $*" >&2
    exit 1
}

if (( $# < 1 || $# > 2 )); then
    usage
fi

action="$1"
filename="${2:-backup.tar.xz}"

# Prevent path traversal and unexpected output paths.
if [[ -z "$filename" ||
      "$filename" == "." ||
      "$filename" == ".." ||
      "$filename" == */* ||
      "$filename" != *.tar.xz ]]; then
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

detect_volumes() {
    volumes=()

    while read -r device mountpoint rest; do
        [[ "$device" == /dev/* ]] || continue

        case "$mountpoint" in
            /backup|/etc/resolv.conf|/etc/hostname|/etc/hosts)
                continue
                ;;
        esac

        [[ -d "$mountpoint" ]] || continue
        volumes+=("$mountpoint")
    done < /proc/mounts
}

case "$action" in
    backup)
        [[ ! -e "$archive" ]] ||
            error "Archive already exists: $archive"

        detect_volumes

        if (( ${#volumes[@]} == 0 )); then
            error "No volumes were detected"
        fi

        echo "Volumes detected: ${volumes[*]}"
        echo "Creating archive..."

        tmpfile="$(mktemp "${archive}.tmp.XXXXXXXX")" ||
            error "Failed to create temporary archive"

        tar --create --recursion --xz \
            "${tar_opts[@]}" \
            --file "$tmpfile" \
            --one-file-system \
            -- "${volumes[@]}"

        [[ -s "$tmpfile" ]] ||
            error "Created archive is empty"

        xz -t -- "$tmpfile"
        tar -tf "$tmpfile" > /dev/null

        # Atomic publication without overwriting an existing archive.
        ln -- "$tmpfile" "$archive" ||
            error "Failed to publish archive"

        rm -f -- "$tmpfile"
        tmpfile=""

        echo "Written to $archive"
        ;;

    restore)
        [[ -s "$archive" ]] ||
            error "Archive does not exist or is empty: $archive"

        echo "Validating archive..."
        xz -t -- "$archive"
        tar -tf "$archive" > /dev/null

        echo "Restoring from $archive"

        tar --extract --preserve-permissions \
            "${tar_opts[@]}" \
            --file "$archive" \
            -C /

        echo "Restore completed"
        ;;

    *)
        usage
        ;;
esac
