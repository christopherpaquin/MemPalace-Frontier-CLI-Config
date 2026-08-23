#!/usr/bin/env bash
# Configures Antigravity's MCP client to reach MemPalace over HTTP.
#
# Antigravity is a VS Code fork and exposes only `--add-mcp <json>` on its
# CLI (no `--remove-mcp`, no `--list-mcp`). There's no published schema for
# that flag's JSON beyond the `--help` example (`{"name":...,"command":...}`
# for a stdio server); the "type": "http" / "url" / "headers" shape used
# here is inferred from VS Code's own mcp.json convention, which Antigravity
# inherits as a fork. Verify the result in-app after running this (Settings
# -> MCP Servers) rather than trusting it blindly -- see README "Known
# limitations".
#
# --add-mcp writes into the user-profile mcp.json that VS Code forks use,
# keyed by server name, so re-running with the same name overwrites in
# place rather than duplicating -- this makes it safe to re-run.

antigravity_mcp_config_path() {
  echo "$HOME/.config/Antigravity/User/mcp.json"
}

configure_antigravity() {
  local antigravity_cmd payload
  antigravity_cmd="$(command_path antigravity)"
  if [[ -z "$antigravity_cmd" ]]; then
    warn "Antigravity: 'antigravity' executable not found on PATH, skipping"
    return 0
  fi
  if [[ -z "${DISPLAY:-}" && -z "${WAYLAND_DISPLAY:-}" ]]; then
    warn "Antigravity: no DISPLAY/WAYLAND_DISPLAY in this session; --add-mcp may fail or hang if it needs a running instance. Skipping -- run install.sh from a desktop terminal instead."
    return 0
  fi

  payload="$(
    printf '{"name":"mempalace","type":"http","url":%s,"headers":{"Authorization":%s}}' \
      "$(json_string "$MEMPALACE_MCP_URL")" \
      "$(json_string "Bearer ${MEMPALACE_MCP_HTTP_TOKEN}")"
  )"

  info "Antigravity: registering mempalace MCP server"
  "$antigravity_cmd" --add-mcp "$payload" ||
    {
      error "Antigravity: '--add-mcp' failed"
      return 1
    }
  info "Antigravity: mempalace MCP server registered (verify in Settings -> MCP Servers)"
}

# Minimal JSON string escaper (no external jq dependency for this one call).
json_string() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  printf '"%s"' "$s"
}

remove_antigravity() {
  local config_path
  config_path="$(antigravity_mcp_config_path)"
  if [[ ! -f "$config_path" ]]; then
    info "Antigravity: no mcp.json found at $config_path, nothing to remove"
    return 0
  fi
  if ! command -v jq > /dev/null 2>&1; then
    warn "Antigravity: jq not found, cannot safely remove the mempalace entry from $config_path -- remove it manually via Settings -> MCP Servers"
    return 0
  fi
  local temp
  temp="$(mktemp "${config_path}.XXXXXX")"
  if jq 'if has("servers") then del(.servers.mempalace) else . end' "$config_path" > "$temp" && mv "$temp" "$config_path"; then
    info "Antigravity: removed mempalace entry from $config_path (if present)"
  else
    rm -f -- "$temp"
    error "Antigravity: failed to update $config_path"
    return 1
  fi
}

check_antigravity() {
  local antigravity_cmd config_path
  antigravity_cmd="$(command_path antigravity)"
  [[ -n "$antigravity_cmd" ]] || {
    echo "[SKIP] Antigravity not installed"
    return 0
  }
  config_path="$(antigravity_mcp_config_path)"
  if [[ -f "$config_path" ]] && grep -q '"mempalace"' "$config_path" 2> /dev/null; then
    echo "[PASS] Antigravity -> mempalace entry found in $config_path"
  else
    echo "[FAIL] Antigravity -> no mempalace entry found in $config_path (confirm manually in Settings -> MCP Servers; the exact file path is inferred, not guaranteed)"
    return 1
  fi
}
