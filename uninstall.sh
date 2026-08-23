#!/usr/bin/env bash
# Removes everything install.sh created: the mempalace MCP registration from
# each configured CLI, the Codex token env file, and the shell rc blocks
# that source it. Does not touch MemPalace itself (a separate, external
# service this repo never deploys).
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
  if [[ -f "$ENV_FILE" ]]; then
    load_env
  else
    warn "$ENV_FILE not found; removing from all three CLIs using defaults"
  fi

  remove_claude
  remove_codex
  remove_antigravity

  info "Done. MemPalace itself was not touched -- it's a separate, externally deployed service."
}

main "$@"
