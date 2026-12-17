#!/usr/bin/env bash
# Back up the project's irreplaceable data (raw snapshots and manifest) with restic.
# The FastF1 cache, DuckDB warehouse and MLflow runs are rebuildable and not backed up.
# Usage, from the repo root: scripts/backup.sh
set -euo pipefail

cd "$(dirname "$0")/.."
set -a; source .env; set +a

: "${F1_DATA_ROOT:?F1_DATA_ROOT is not set in .env}"
: "${RESTIC_REPOSITORY:?RESTIC_REPOSITORY is not set in .env}"
: "${RESTIC_PASSWORD_FILE:?RESTIC_PASSWORD_FILE is not set in .env}"

if [[ ! -d "$RESTIC_REPOSITORY" ]]; then
  echo "Backup drive not mounted: $RESTIC_REPOSITORY not found." >&2
  exit 1
fi

mkdir -p "$F1_DATA_ROOT/raw" "$F1_DATA_ROOT/manifest"

restic backup "$F1_DATA_ROOT/raw" "$F1_DATA_ROOT/manifest" --tag f1
restic check