#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SECRET_FILE="${SCRIPT_DIR}/../k8s/base/secret.yaml"
SUPPORTED_TYPES=("scram-sha-256" "scram-sha-1" "plain" "login")

usage() {
  cat <<EOF
Usage:
  $0 add --user <username> [--password <password>] [--type <mechanism>]
  $0 remove --user <username>
  $0 list

Manages SMTP credentials in $SECRET_FILE.
Commit and push changes for FluxCD to apply.

Options:
  --user       Username for the SMTP account
  --password   Password (auto-generated if omitted)
  --type       Auth mechanism: scram-sha-256 (default), scram-sha-1, plain, login
EOF
  exit 1
}

generate_password() {
  openssl rand -base64 24
}

validate_type() {
  local type="$1"
  for supported in "${SUPPORTED_TYPES[@]}"; do
    if [[ "$type" == "$supported" ]]; then
      return 0
    fi
  done
  echo "Error: unsupported type '$type'"
  echo "Supported types: ${SUPPORTED_TYPES[*]}"
  exit 1
}

get_current_users() {
  if [[ ! -f "$SECRET_FILE" ]]; then
    echo ""
    return
  fi
  # Extract indented lines under "users: |"
  sed -n '/^  users: |/,/^  [^ ]/{/^    /p}' "$SECRET_FILE" | sed 's/^    //'
}

get_tls_block() {
  if [[ ! -f "$SECRET_FILE" ]]; then
    echo ""
    return
  fi
  # Extract tls.crt and tls.key blocks
  sed -n '/^  tls\./,$ p' "$SECRET_FILE"
}

write_secret() {
  local users="$1"
  local users_block=""
  local tls_block

  tls_block="$(get_tls_block)"

  if [[ -n "$users" ]]; then
    users_block="$(echo "$users" | sed 's/^/    /')"
  fi

  cat > "$SECRET_FILE" <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: postfix-relay-credentials
type: Opaque
stringData:
  users: |
${users_block}
${tls_block}
EOF
}

cmd_add() {
  local username=""
  local password=""
  local type="scram-sha-256"

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --user)     username="$2"; shift 2 ;;
      --password) password="$2"; shift 2 ;;
      --type)     type="$2"; shift 2 ;;
      *)          echo "Error: unknown option '$1'"; usage ;;
    esac
  done

  [[ -z "$username" ]] && { echo "Error: --user is required"; usage; }

  validate_type "$type"

  if [[ -z "$password" ]]; then
    password="$(generate_password)"
    echo "Generated password for '$username': $password"
  fi

  local current
  current="$(get_current_users)"

  # Remove existing entry for this user if present
  local updated
  updated="$(echo "$current" | grep -v "^${username}:" || true)"

  # Append new entry
  if [[ -n "$updated" ]]; then
    updated="${updated}"$'\n'"${username}:${password}"
  else
    updated="${username}:${password}"
  fi

  write_secret "$updated"

  echo ""
  echo "Added user '$username' to $(basename "$SECRET_FILE")."
  echo "Auth type: $type"
  echo ""
  echo "Client configuration:"
  echo "  Server:    <relay-host>:587"
  echo "  Username:  $username"
  echo "  Password:  $password"
  echo "  Auth:      ${type^^}"
  echo "  TLS:       STARTTLS"
  echo ""
  echo "Commit and push for FluxCD to apply."
}

cmd_remove() {
  local username=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --user) username="$2"; shift 2 ;;
      *)      echo "Error: unknown option '$1'"; usage ;;
    esac
  done

  [[ -z "$username" ]] && { echo "Error: --user is required"; usage; }

  local current
  current="$(get_current_users)"

  local updated
  updated="$(echo "$current" | grep -v "^${username}:" || true)"

  write_secret "$updated"
  echo "Removed user '$username' from $(basename "$SECRET_FILE")."
  echo "Commit and push for FluxCD to apply."
}

cmd_list() {
  local current
  current="$(get_current_users)"
  if [[ -z "$current" ]]; then
    echo "No users found in $(basename "$SECRET_FILE")."
    return
  fi
  echo "Users in $(basename "$SECRET_FILE"):"
  echo "$current" | awk -F: '{ if ($1 != "") print "  " $1 }'
}

[[ $# -lt 1 ]] && usage

COMMAND="$1"
shift

case "$COMMAND" in
  add)    cmd_add "$@" ;;
  remove) cmd_remove "$@" ;;
  list)   cmd_list ;;
  *)      usage ;;
esac
