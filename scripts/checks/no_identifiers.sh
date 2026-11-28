#!/usr/bin/env bash
# Fails if a tracked file holds a Snowflake account identifier, an account URL or key material.
# CI passes SNOWFLAKE_ACCOUNT (org-account) from secrets; locally, export it before committing.
set -euo pipefail

found=0
exclude=":(exclude)scripts/checks/*"

check() {
  local mode="$1" pattern="$2" label="$3" files rc
  if files="$(git grep --cached -I -l -i "$mode" -e "$pattern" -- . "$exclude")"; then
    echo "FOUND  $label in:"
    echo "$files"
    found=1
  else
    rc=$?
    if [[ $rc -eq 1 ]]; then
      echo "CLEAN  $label"
    else
      echo "ERROR  $label"
      found=1
    fi
  fi
}

if [[ -n "${SNOWFLAKE_ACCOUNT:-}" ]]; then
  check -F "$SNOWFLAKE_ACCOUNT" "snowflake account identifier"
else
  echo "SKIP   snowflake account identifier (SNOWFLAKE_ACCOUNT not set)"
fi
check -F ".snowflakecomputing.com" "snowflake account url"
check -F "PRIVATE KEY-----" "private key"
check -E "RSA_PUBLIC_KEY *= *'MII" "public key value"

if [[ $found -eq 0 ]]; then
  echo "CLEAN"
  exit 0
fi
echo "FOUND: fix the files listed above before committing"
exit 1
