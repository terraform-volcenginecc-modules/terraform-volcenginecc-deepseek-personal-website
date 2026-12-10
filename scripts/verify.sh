#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

SITE_URL="${1:-}"
if [ -z "$SITE_URL" ]; then
  SITE_URL="$(terraform output -raw site_url)"
fi

for attempt in $(seq 1 60); do
  if curl --fail --silent --show-error \
    --max-time 10 \
    "$SITE_URL/health" >/dev/null; then
    echo "PASS: Open WebUI health endpoint is available at $SITE_URL/health"
    break
  fi

  if [ "$attempt" -eq 60 ]; then
    echo "FAIL: Open WebUI did not become healthy within 10 minutes." >&2
    exit 1
  fi

  sleep 10
done

status_code="$(
  curl --silent --output /dev/null --write-out '%{http_code}' \
    --max-time 10 \
    "$SITE_URL/api/v1/chats/"
)"

case "$status_code" in
  401|403)
    echo "PASS: Unauthenticated chat API access is rejected with HTTP $status_code."
    ;;
  *)
    echo "FAIL: Expected unauthenticated chat API access to return 401 or 403, got $status_code." >&2
    exit 1
    ;;
esac
