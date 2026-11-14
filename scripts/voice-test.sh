#!/usr/bin/env bash
# Sends a recording to the gateway and prints raw text, cleaned text and timings.
# Usage: scripts/voice-test.sh <recording> [auto|<language code>] [full|light|off]
# Reads MAATU_URL and MAATU_TOKEN from the environment or from .env in the repo root.
set -euo pipefail

env_file="$(dirname "$0")/../.env"
# shellcheck disable=SC1090
[ -f "$env_file" ] && source "$env_file"

file="${1:?usage: voice-test.sh <recording> [auto|<language code>] [full|light|off]}"
[ -f "$file" ] || { echo "no such file: $file" >&2; exit 1; }
: "${MAATU_TOKEN:?set MAATU_TOKEN in .env or the environment}"
url="${MAATU_URL:-http://localhost:8787}"

# Last line of the output is curl's wall-clock time: upload + gateway + download.
out=$(curl -sS -w '\n%{http_code} %{time_total}' \
  -H "Authorization: Bearer $MAATU_TOKEN" \
  -F "audio=@$file" -F "language=${2:-auto}" -F "cleanup=${3:-full}" \
  "$url/dictate")
body="${out%$'\n'*}"
read -r status seconds <<<"${out##*$'\n'}"

if [ "$status" != 200 ]; then
  echo "HTTP $status: $body" >&2
  exit 1
fi

jq -r '"raw:      \(.raw)
text:     \(.text)
language: \(.language)   provider: \(.provider)
gateway:  stt \(.timings_ms.stt) ms + cleanup \(.timings_ms.cleanup) ms = \(.timings_ms.total) ms"' <<<"$body"
echo "end to end: ${seconds}s"
