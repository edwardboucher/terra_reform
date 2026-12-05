#!/bin/bash
# Syncs Guacamole administrators for SAML logins via the REST API, driven by a
# JSON definitions file. All rights are held by one managed user group
# ($GUAC_SAML_ADMIN_GROUP, default "saml-admins"): its members are made to match
# the file exactly, so a name removed from the file loses admin rights.
# Administrators granted by hand in the UI are never touched. Safe to re-run.
#
# Usage: guac_saml_admins.sh <admin_user> <admin_pass> <saml_admins.json>
#
# saml_admins.json format:
# { "users": ["alice@example.com"], "groups": ["guac-admins"] }

set -euo pipefail

GUAC_ADMIN_USER="${1:?usage: $0 <admin_user> <admin_pass> <saml_admins_json_path>}"
GUAC_ADMIN_PASS="${2:?usage: $0 <admin_user> <admin_pass> <saml_admins_json_path>}"
ADMINS_FILE="${3:?usage: $0 <admin_user> <admin_pass> <saml_admins_json_path>}"

GUAC_BASE_URL="${GUAC_BASE_URL:-https://localhost:8443}"
GUAC_SAML_ADMIN_GROUP="${GUAC_SAML_ADMIN_GROUP:-saml-admins}"
CURL=(curl -sk)

# Same retry as guac_add_connections.sh: nginx answers (502) well before the
# guacamole webapp and its DB schema are ready.
echo "Waiting for Guacamole API and authenticating as ${GUAC_ADMIN_USER}..."
AUTH_TOKEN=""
for i in $(seq 1 60); do
  AUTH_RESPONSE=$("${CURL[@]}" -X POST \
    --data-urlencode "username=${GUAC_ADMIN_USER}" \
    --data-urlencode "password=${GUAC_ADMIN_PASS}" \
    "${GUAC_BASE_URL}/api/tokens" || true)
  AUTH_TOKEN=$(echo "$AUTH_RESPONSE" | jq -r '.authToken // empty' 2>/dev/null || true)
  if [ -n "$AUTH_TOKEN" ]; then
    break
  fi
  sleep 5
done

if [ -z "$AUTH_TOKEN" ]; then
  echo "Failed to authenticate to Guacamole: $AUTH_RESPONSE" >&2
  exit 1
fi

DATA_SOURCE=$(echo "$AUTH_RESPONSE" | jq -r '.dataSource // empty')
API="${GUAC_BASE_URL}/api/session/data/${DATA_SOURCE}"

# Runs an API call and fails the script on any non-2xx status.
api() {
  local METHOD="$1" PATH_PART="$2" BODY="${3:-}" OUT STATUS
  OUT=$(mktemp)
  local ARGS=(-X "$METHOD" -o "$OUT" -w '%{http_code}')
  if [ -n "$BODY" ]; then
    ARGS+=(-H "Content-Type: application/json" -d "$BODY")
  fi
  STATUS=$("${CURL[@]}" "${ARGS[@]}" "${API}${PATH_PART}?token=${AUTH_TOKEN}")
  if [ "${STATUS:0:1}" != "2" ]; then
    echo "${METHOD} ${PATH_PART} failed with HTTP ${STATUS}: $(cat "$OUT")" >&2
    rm -f "$OUT"
    return 1
  fi
  cat "$OUT"
  rm -f "$OUT"
}

# URL-encodes a value for use as one path segment (usernames are often emails).
encode() {
  jq -rn --arg v "$1" '$v | @uri'
}

# Prints the path to PATCH-add every wanted entry and remove every other one.
# $1 = JSON array currently set, $2 = JSON array wanted.
membership_patch() {
  jq -cn --argjson have "$1" --argjson want "$2" '
    ([$want[] | select(. as $n | $have | index($n) | not) | {op: "add", path: "/", value: .}]) +
    ([$have[] | select(. as $n | $want | index($n) | not) | {op: "remove", path: "/", value: .}])'
}

WANT_USERS=$(jq -c '.users // []' "$ADMINS_FILE")
WANT_GROUPS=$(jq -c '.groups // []' "$ADMINS_FILE")
GROUP=$(encode "$GUAC_SAML_ADMIN_GROUP")
GROUP_EXISTS=$(api GET /userGroups | jq --arg g "$GUAC_SAML_ADMIN_GROUP" 'has($g)')

if [ "$GROUP_EXISTS" = "false" ]; then
  if [ "$WANT_USERS" = "[]" ] && [ "$WANT_GROUPS" = "[]" ]; then
    echo "No SAML administrators configured"
    exit 0
  fi
  echo "Creating user group '${GUAC_SAML_ADMIN_GROUP}'"
  api POST /userGroups "$(jq -cn --arg g "$GUAC_SAML_ADMIN_GROUP" '{identifier: $g, attributes: {}}')" >/dev/null
fi

api PATCH "/userGroups/${GROUP}/permissions" \
  '[{"op":"add","path":"/systemPermissions","value":"ADMINISTER"}]' >/dev/null

# A group can only hold accounts that exist in the database. The password is
# random and discarded: these accounts only ever sign in through the IdP.
EXISTING_USERS=$(api GET /users)
echo "$WANT_USERS" | jq -r '.[]' | while read -r NAME; do
  if [ "$(echo "$EXISTING_USERS" | jq --arg n "$NAME" 'has($n)')" = "false" ]; then
    echo "Creating user '${NAME}'"
    api POST /users "$(jq -cn --arg n "$NAME" --arg p "$(openssl rand -hex 32)" \
      '{username: $n, password: $p, attributes: {}}')" >/dev/null
  fi
done

EXISTING_GROUPS=$(api GET /userGroups)
echo "$WANT_GROUPS" | jq -r '.[]' | while read -r NAME; do
  if [ "$(echo "$EXISTING_GROUPS" | jq --arg n "$NAME" 'has($n)')" = "false" ]; then
    echo "Creating user group '${NAME}'"
    api POST /userGroups "$(jq -cn --arg n "$NAME" '{identifier: $n, attributes: {}}')" >/dev/null
  fi
done

USERS_PATCH=$(membership_patch "$(api GET "/userGroups/${GROUP}/memberUsers")" "$WANT_USERS")
if [ "$USERS_PATCH" != "[]" ]; then
  echo "Updating '${GUAC_SAML_ADMIN_GROUP}' users: ${USERS_PATCH}"
  api PATCH "/userGroups/${GROUP}/memberUsers" "$USERS_PATCH" >/dev/null
fi

GROUPS_PATCH=$(membership_patch "$(api GET "/userGroups/${GROUP}/memberUserGroups")" "$WANT_GROUPS")
if [ "$GROUPS_PATCH" != "[]" ]; then
  echo "Updating '${GUAC_SAML_ADMIN_GROUP}' groups: ${GROUPS_PATCH}"
  api PATCH "/userGroups/${GROUP}/memberUserGroups" "$GROUPS_PATCH" >/dev/null
fi

echo "done"
