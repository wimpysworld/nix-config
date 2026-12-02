#!/usr/bin/env bash
# Copy local-only persistent GoToSocial media from the live R2 bucket to
# separate private backup buckets on Cloudflare R2 and IDrive e2.
# Expects RCLONE_CONFIG_R2_* and RCLONE_CONFIG_IDRIVE_* in the environment.

set -euo pipefail

STORAGE_PREFIX="/var/lib/gotosocial/storage/"
SOURCE_REMOTE="${SOURCE_REMOTE:-r2:wimpysworld-gotosocial}"
DEST_REMOTES=(
  "r2:wimpysworld-gotosocial-media"
  "idrive:wimpysworld-gotosocial-media"
)

TMPFILE=$(mktemp)
trap 'rm -f "${TMPFILE}"' EXIT

for media in attachment emoji; do
  # gotosocial-admin runs inside a transient systemd unit; collect its full
  # output before filtering so SIGPIPE cannot leave the unit still exiting.
  raw_output=$(/run/current-system/sw/bin/gotosocial-admin media "list-${media}s" --local-only)
  printf '%s\n' "${raw_output}" \
    | tr -d '\r' \
    | grep -v '^timestamp=' \
    | grep "/${media}/" \
    | sed "s|^${STORAGE_PREFIX}||" \
    >> "${TMPFILE}" || true
  # Allow systemd to finish unloading the transient gotosocial-admin.service unit.
  sleep 2
done

sort -u -o "${TMPFILE}" "${TMPFILE}"

file_count=$(wc -l < "${TMPFILE}")
echo "Local persistent media objects to copy: ${file_count}"

if [ "${file_count}" -eq 0 ]; then
  echo "No local persistent media objects found; nothing to copy."
  exit 0
fi

failed=0
for dest in "${DEST_REMOTES[@]}"; do
  echo "Copying local persistent media to ${dest}..."
  if ! rclone copy \
    "${SOURCE_REMOTE}" \
    "${dest}" \
    --files-from "${TMPFILE}" \
    --size-only \
    --fast-list \
    --s3-no-check-bucket \
    --transfers 16 \
    --checkers 32 \
    --retries 5 \
    --low-level-retries 10 \
    --stats 30s \
    --stats-one-line \
    --stats-log-level NOTICE; then
    echo "ERROR: Copy to ${dest} failed" >&2
    failed=1
  fi
done

exit "${failed}"
