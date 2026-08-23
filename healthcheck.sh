#!/usr/bin/env bash
# Verifies MemPalace is actually reachable and that each configured CLI
# really has the mempalace MCP server registered -- not just that install.sh
# exited 0.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/common.sh
source "$SCRIPT_DIR/scripts/common.sh"
# shellcheck source=scripts/configure-claude.sh
source "$SCRIPT_DIR/scripts/configure-claude.sh"
# shellcheck source=scripts/configure-codex.sh
source "$SCRIPT_DIR/scripts/configure-codex.sh"
# shellcheck source=scripts/configure-antigravity.sh
source "$SCRIPT_DIR/scripts/configure-antigravity.sh"

check_mempalace_reachable() {
  local response
  response="$(curl -sS --connect-timeout 3 --max-time 10 -X POST "$MEMPALACE_MCP_URL" \
    -H "Authorization: Bearer ${MEMPALACE_MCP_HTTP_TOKEN}" \
    -H "Content-Type: application/json" \
    -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"mempalace_kg_stats","arguments":{}}}' \
    2>&1)" || {
    echo "[FAIL] MemPalace MCP endpoint unreachable at $MEMPALACE_MCP_URL: $response"
    return 1
  }
  if grep -q '"result"' <<< "$response"; then
    echo "[PASS] MemPalace MCP endpoint reachable and authenticated ($MEMPALACE_MCP_URL)"
  else
    echo "[FAIL] MemPalace MCP endpoint responded but not as expected: $response"
    return 1
  fi
}

main() {
  set_defaults
  load_env
  validate_env
  resolve_token

  local failures=0
  check_mempalace_reachable || failures=$((failures + 1))

  is_true "$CONFIGURE_CLAUDE" && { check_claude || failures=$((failures + 1)); }
  is_true "$CONFIGURE_CODEX" && { check_codex || failures=$((failures + 1)); }
  is_true "$CONFIGURE_ANTIGRAVITY" && { check_antigravity || failures=$((failures + 1)); }

  echo
  if [[ "$failures" -eq 0 ]]; then
    echo "All checks passed."
    exit 0
  else
    echo "$failures check(s) failed."
    exit 1
  fi
}

main "$@"
