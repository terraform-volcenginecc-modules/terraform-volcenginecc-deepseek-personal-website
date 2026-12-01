#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

export TF_CLI_CONFIG_FILE="${TF_CLI_CONFIG_FILE:-/dev/null}"

terraform fmt -check -recursive
terraform init -backend=false -input=false
terraform validate

provider_output="$(terraform providers)"
unexpected_providers="$(
  printf '%s\n' "$provider_output" |
    grep -E 'provider\["registry\.terraform\.io/' |
    grep -Ev 'provider\["registry\.terraform\.io/(volcengine/volcenginecc|hashicorp/time)"\]' || true
)"

if [ -n "$unexpected_providers" ]; then
  printf 'Unexpected providers detected:\n%s\n' "$unexpected_providers" >&2
  exit 1
fi

forbidden_matches="$(
  find . -type f \( -name '*.tf' -o -name '*.tftpl' \) -exec \
    grep -n -E \
    '(local-exec|remote-exec|data[[:space:]]+"external"|ARK_API_KEY[[:space:]]*=|VOLCENGINE_SECRET_KEY[[:space:]]*=)' \
    {} + || true
)"

if [ -n "$forbidden_matches" ]; then
  printf '%s\n' "$forbidden_matches"
  echo "Forbidden execution mechanism or secret assignment detected." >&2
  exit 1
fi

bootstrap_template="modules/open_webui/templates/bootstrap.sh.tftpl"
bootstrap_payload_bytes="$(wc -c < "$bootstrap_template")"

if [ "$bootstrap_payload_bytes" -gt 16384 ]; then
  echo "Rendered ECS user data may exceed the 16 KiB pre-encoding limit." >&2
  exit 1
fi

echo "Static checks passed."
