#!/usr/bin/env bash
# Copies the images' originals to off-host storage with restic. The variants are made again from them by the
# IMAGE_VARIANTS maintenance job, so they are left out, as are unfinished uploads.
# RESTIC_REPOSITORY and RESTIC_PASSWORD_FILE must be set, e.g. in the environment of the cron job.
set -euo pipefail

cd "$(dirname "$0")/.."
: "${RESTIC_REPOSITORY:?set RESTIC_REPOSITORY}"
: "${RESTIC_PASSWORD_FILE:?set RESTIC_PASSWORD_FILE}"

# The media folder: from the environment or .env, as in compose.yaml
MEDIA_DIR=${MEDIA_DIR:-$(sed -n 's/^MEDIA_DIR=//p' .env 2>/dev/null | tail -n 1 || true)}
MEDIA_DIR=${MEDIA_DIR:-./data/media}

restic backup --retry-lock 30m --tag spexipedia --exclude '*.webp' --exclude '*.jpg' "$MEDIA_DIR/images" "$MEDIA_DIR/trash"
restic forget --retry-lock 30m --tag spexipedia --keep-daily 14 --keep-weekly 8 --keep-monthly 12 --prune
