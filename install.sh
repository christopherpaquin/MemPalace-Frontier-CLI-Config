#!/usr/bin/env bash
# Configures MemPalace as an MCP memory server for whichever of
# Claude Code, Codex CLI, and Antigravity are installed on this workstation.
# Safe to re-run: every configurator converges to the desired state instead
# of duplicating entries.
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

main() {
  set_defaults
  load_env
  validate_env
  resolve_token

  local failures=0

  if is_true "$CONFIGURE_CLAUDE"; then
    configure_claude || failures=$((failures + 1))
  else
    info "Claude: disabled in $ENV_FILE, skipping"
  fi

  if is_true "$CONFIGURE_CODEX"; then
    configure_codex || failures=$((failures + 1))
  else
    info "Codex: disabled in $ENV_FILE, skipping"
  fi

  if is_true "$CONFIGURE_ANTIGRAVITY"; then
    configure_antigravity || failures=$((failures + 1))
  else
    info "Antigravity: disabled in $ENV_FILE, skipping"
  fi

  echo
  if [[ "$failures" -eq 0 ]]; then
    info "Done. Run ./healthcheck.sh to verify the resulting configuration."
    exit 0
  else
    error "$failures configurator(s) failed; see [FAIL] lines above."
    exit 1
  fi
}

main "$@"
