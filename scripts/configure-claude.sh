#!/usr/bin/env bash
# Configures Claude Code's `claude mcp` client to reach MemPalace over HTTP.

configure_claude() {
  local claude_cmd
  claude_cmd="$(command_path claude)"
  if [[ -z "$claude_cmd" ]]; then
    warn "Claude: 'claude' executable not found on PATH, skipping"
    return 0
  fi

  info "Claude: registering mempalace MCP server (scope: $CLAUDE_MCP_SCOPE)"
  # Idempotent: drop any previous registration under this name first so
  # re-running converges instead of failing on a duplicate/stale entry.
  "$claude_cmd" mcp remove mempalace -s "$CLAUDE_MCP_SCOPE" > /dev/null 2>&1 || true
  "$claude_cmd" mcp add --transport http mempalace "$MEMPALACE_MCP_URL" \
    -s "$CLAUDE_MCP_SCOPE" \
    --header "Authorization: Bearer ${MEMPALACE_MCP_HTTP_TOKEN}" ||
    {
      error "Claude: 'claude mcp add' failed"
      return 1
    }
  info "Claude: mempalace MCP server registered"
}

remove_claude() {
  local claude_cmd
  claude_cmd="$(command_path claude)"
  [[ -n "$claude_cmd" ]] || {
    warn "Claude: 'claude' executable not found on PATH, skipping removal"
    return 0
  }
  if "$claude_cmd" mcp remove mempalace -s "$CLAUDE_MCP_SCOPE" > /dev/null 2>&1; then
    info "Claude: removed mempalace MCP server"
  else
    info "Claude: mempalace MCP server was not registered"
  fi
}

check_claude() {
  local claude_cmd
  claude_cmd="$(command_path claude)"
  [[ -n "$claude_cmd" ]] || {
    echo "[SKIP] Claude not installed"
    return 0
  }
  if "$claude_cmd" mcp get mempalace > /dev/null 2>&1; then
    echo "[PASS] Claude -> mempalace MCP server registered"
  else
    echo "[FAIL] Claude -> mempalace MCP server not found"
    return 1
  fi
}
