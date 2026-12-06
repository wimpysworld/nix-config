#!/usr/bin/env bash
# Send a plain-text message to the Telegram chat that Gatus alerts to.
# NOTIFY_TELEGRAM_ENV names the Gatus environment file, which holds
# GATUS_TELEGRAM_TOKEN and GATUS_TELEGRAM_CHAT_ID. Plain text, because the
# Markdown modes reject unescaped characters such as "." and "-", and
# Telegram then drops the message.

set -euo pipefail

if [ "$#" -eq 0 ]; then
  echo "Usage: notify-telegram MESSAGE" >&2
  exit 1
fi

# shellcheck source=/dev/null
. "${NOTIFY_TELEGRAM_ENV}"

text="$*"
# Telegram rejects messages longer than 4096 characters.
text="${text:0:4000}"

# Pass the token to curl on stdin, so it never appears in the process list.
printf 'url = "https://api.telegram.org/bot%s/sendMessage"\n' "${GATUS_TELEGRAM_TOKEN}" |
  curl --fail --silent --show-error \
    --connect-timeout 10 --max-time 30 \
    --retry 5 --retry-delay 30 --retry-all-errors \
    --config - --output /dev/null \
    --data-urlencode "chat_id=${GATUS_TELEGRAM_CHAT_ID}" \
    --data-urlencode "text=${text}"
