#!/usr/bin/env bash
# Configures Codex CLI's `codex mcp` client to reach MemPalace over HTTP.
#
# Codex reads the bearer token from a named environment variable at process
# start rather than storing the literal secret in ~/.codex/config.toml
# (`codex mcp add --bearer-token-env-var`). That means MEMPALACE_MCP_HTTP_TOKEN
# has to be present in the environment of every shell that later runs
# `codex`, not just in this installer's own process. We write the token to a
# dedicated 0600 env file and source it from shell rc files via a single
# marker-delimited block (same pattern nvm/pyenv/direnv use), so install.sh
# stays idempotent and uninstall.sh can cleanly remove exactly what it added.

configure_codex() {
  local codex_cmd
  codex_cmd="$(command_path codex)"
  if [[ -z "$codex_cmd" ]]; then
    warn "Codex: 'codex' executable not found on PATH, skipping"
    return 0
  fi

  write_codex_env_file ||
    {
      error "Codex: failed to write $CODEX_ENV_FILE"
      return 1
    }
  ensure_rc_block "$HOME/.bashrc" "[ -f \"$CODEX_ENV_FILE\" ] && . \"$CODEX_ENV_FILE\"" ||
    {
      error "Codex: failed to update ~/.bashrc"
      return 1
    }
  ensure_rc_block "$HOME/.profile" "[ -f \"$CODEX_ENV_FILE\" ] && . \"$CODEX_ENV_FILE\"" ||
    {
      error "Codex: failed to update ~/.profile"
      return 1
    }

  info "Codex: registering mempalace MCP server"
  "$codex_cmd" mcp remove mempalace > /dev/null 2>&1 || true
  "$codex_cmd" mcp add mempalace --url "$MEMPALACE_MCP_URL" \
    --bearer-token-env-var MEMPALACE_MCP_HTTP_TOKEN ||
    {
      error "Codex: 'codex mcp add' failed"
      return 1
    }
  info "Codex: mempalace MCP server registered"
  warn "Codex: MEMPALACE_MCP_HTTP_TOKEN is exported by ~/.bashrc / ~/.profile from now on; open a new shell (or 'source ~/.bashrc') before running codex"
}

write_codex_env_file() {
  local dir
  dir="$(dirname -- "$CODEX_ENV_FILE")"
  mkdir -p -- "$dir"
  chmod 700 -- "$dir"
  umask 077
  printf 'export MEMPALACE_MCP_HTTP_TOKEN=%q\n' "$MEMPALACE_MCP_HTTP_TOKEN" > "$CODEX_ENV_FILE"
  chmod 600 -- "$CODEX_ENV_FILE"
}

remove_codex() {
  local codex_cmd
  codex_cmd="$(command_path codex)"
  if [[ -n "$codex_cmd" ]]; then
    if "$codex_cmd" mcp remove mempalace > /dev/null 2>&1; then
      info "Codex: removed mempalace MCP server"
    else
      info "Codex: mempalace MCP server was not registered"
    fi
  else
    warn "Codex: 'codex' executable not found on PATH, skipping removal"
  fi
  remove_rc_block "$HOME/.bashrc"
  remove_rc_block "$HOME/.profile"
  rm -f -- "$CODEX_ENV_FILE"
}

check_codex() {
  local codex_cmd
  codex_cmd="$(command_path codex)"
  [[ -n "$codex_cmd" ]] || {
    echo "[SKIP] Codex not installed"
    return 0
  }
  if "$codex_cmd" mcp get mempalace > /dev/null 2>&1; then
    echo "[PASS] Codex -> mempalace MCP server registered"
  else
    echo "[FAIL] Codex -> mempalace MCP server not found"
    return 1
  fi
  if [[ -f "$CODEX_ENV_FILE" ]]; then
    local mode
    mode="$(stat -c '%a' "$CODEX_ENV_FILE" 2> /dev/null || echo unknown)"
    if [[ "$mode" != "600" ]]; then
      echo "[FAIL] Codex -> $CODEX_ENV_FILE exists but has mode $mode, expected 600"
      return 1
    fi
    if ! grep -q '^export MEMPALACE_MCP_HTTP_TOKEN=' "$CODEX_ENV_FILE"; then
      echo "[FAIL] Codex -> $CODEX_ENV_FILE exists but does not set MEMPALACE_MCP_HTTP_TOKEN"
      return 1
    fi
    echo "[PASS] Codex -> MEMPALACE_MCP_HTTP_TOKEN env file present, mode 600 ($CODEX_ENV_FILE)"
  else
    echo "[FAIL] Codex -> MEMPALACE_MCP_HTTP_TOKEN env file missing ($CODEX_ENV_FILE)"
    return 1
  fi
  local rc
  for rc in "$HOME/.bashrc" "$HOME/.profile"; do
    if [[ -f "$rc" ]] && grep -qF "$MARKER_BEGIN" "$rc"; then
      echo "[PASS] Codex -> $rc sources $CODEX_ENV_FILE"
    else
      echo "[FAIL] Codex -> $rc does not source $CODEX_ENV_FILE"
      return 1
    fi
  done
}
