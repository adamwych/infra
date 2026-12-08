#!/usr/bin/env bash
# Runs tofu in one server directory: ./scripts/tofu.sh servers/<name> plan
# Encryption is configured here rather than in each server's .tf, so servers stay a single module call.
set -euo pipefail
: "${TOFU_STATE_PASSPHRASE:?must be set}"

dir=$1
shift

# JSON string escaping is valid HCL, but HCL also treats ${ and %{ as templates.
passphrase=$(jq -rn --arg p "$TOFU_STATE_PASSPHRASE" '$p | @json | gsub("(?<c>[$%])\\{"; "\(.c)\(.c){")')
export TF_ENCRYPTION="
key_provider \"pbkdf2\" \"main\" {
  passphrase = $passphrase
}
method \"aes_gcm\" \"main\" {
  keys = key_provider.pbkdf2.main
}
state {
  method   = method.aes_gcm.main
  enforced = true
}
plan {
  method   = method.aes_gcm.main
  enforced = true
}"

tofu -chdir="$dir" init -input=false >/dev/null
tofu -chdir="$dir" "$@"
