#!/usr/bin/env bats
# Exercises the actual CLI-facing behavior of each configurator: argument
# construction, idempotency, secret-file permissions, and failure
# propagation -- not just the shared helpers in common.sh. Every test runs
# against an isolated $HOME/$TMP so nothing here ever touches the real
# ~/.bashrc, ~/.profile, or ~/.config.

bats_require_minimum_version 1.5.0

setup() {
  REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
  TMP="$(mktemp -d)"
  MOCKBIN="$TMP/bin"
  mkdir -p "$MOCKBIN"
  export HOME="$TMP/home"
  mkdir -p "$HOME"
  # Deliberately NOT the inherited $PATH: the real claude/codex binaries
  # live under ~/.local/bin on this workstation, and a "not installed"
  # test must not silently fall through to them. Curated to just the mock
  # dir plus the standard system dirs the tests' own tool calls need
  # (grep/jq/mktemp/stat/chmod/...), which don't contain claude or codex.
  export PATH="$MOCKBIN:/usr/bin:/bin:/usr/local/bin"
  CALL_LOG="$TMP/calls.log"
  : > "$CALL_LOG"

  # shellcheck source=scripts/common.sh
  source "$REPO_ROOT/scripts/common.sh"
  # shellcheck source=scripts/configure-claude.sh
  source "$REPO_ROOT/scripts/configure-claude.sh"
  # shellcheck source=scripts/configure-codex.sh
  source "$REPO_ROOT/scripts/configure-codex.sh"
  # shellcheck source=scripts/configure-antigravity.sh
  source "$REPO_ROOT/scripts/configure-antigravity.sh"

  set_defaults
  MEMPALACE_MCP_HTTP_TOKEN="fixture-token-value" # pragma: allowlist secret
}

teardown() {
  rm -rf "$TMP"
}

# Writes a mock CLI executable that logs "$1 <args...>" to CALL_LOG and
# exits with the code found in "$TMP/<name>-exit-<subcommand>", or 0.
write_mock() {
  local name="$1"
  local path="$MOCKBIN/$name"
  cat > "$path" << EOF
#!/usr/bin/env bash
printf '%s %s\n' "$name" "\$*" >> "$CALL_LOG"
exit_file="$TMP/${name}-exit-\$1-\$2"
if [ -f "\$exit_file" ]; then
  exit "\$(cat "\$exit_file")"
fi
exit 0
EOF
  chmod +x "$path"
}

@test "configure_claude adds an HTTP mempalace server at the configured scope" {
  write_mock claude
  CLAUDE_MCP_SCOPE=user
  run configure_claude
  [ "$status" -eq 0 ]
  grep -q 'claude mcp remove mempalace -s user' "$CALL_LOG"
  grep -q 'claude mcp add --transport http mempalace http://127.0.0.1:8765/mcp -s user --header Authorization: Bearer fixture-token-value' "$CALL_LOG"
}

@test "configure_claude fails loudly when claude mcp add fails" {
  write_mock claude
  echo 1 > "$TMP/claude-exit-mcp-add"
  run configure_claude
  [ "$status" -ne 0 ]
  [[ "$output" == *"claude mcp add"*"failed"* ]]
}

@test "configure_claude skips cleanly when claude is not installed" {
  run configure_claude
  [ "$status" -eq 0 ]
  [[ "$output" == *"not found on PATH, skipping"* ]]
}

@test "check_claude reports PASS when mcp get succeeds" {
  write_mock claude
  run check_claude
  [ "$status" -eq 0 ]
  [[ "$output" == *"[PASS]"* ]]
}

@test "check_claude reports FAIL when mcp get fails" {
  write_mock claude
  echo 1 > "$TMP/claude-exit-mcp-get"
  run check_claude
  [ "$status" -ne 0 ]
  [[ "$output" == *"[FAIL]"* ]]
}

@test "configure_codex writes a 0600 token file and registers the MCP server" {
  write_mock codex
  run configure_codex
  [ "$status" -eq 0 ]
  [ -f "$CODEX_ENV_FILE" ]
  [ "$(stat -c '%a' "$CODEX_ENV_FILE")" = "600" ]
  grep -q 'export MEMPALACE_MCP_HTTP_TOKEN=fixture-token-value' "$CODEX_ENV_FILE"
  grep -q "codex mcp add mempalace --url http://127.0.0.1:8765/mcp --bearer-token-env-var MEMPALACE_MCP_HTTP_TOKEN" "$CALL_LOG"
}

@test "configure_codex adds exactly one guarded block to bashrc and profile, twice" {
  write_mock codex
  configure_codex
  configure_codex
  [ "$(grep -c "$MARKER_BEGIN" "$HOME/.bashrc")" -eq 1 ]
  [ "$(grep -c "$MARKER_BEGIN" "$HOME/.profile")" -eq 1 ]
}

@test "configure_codex fails when the token file cannot be written" {
  write_mock codex
  # Lock the *parent* of the directory write_codex_env_file creates, so its
  # own `mkdir -p` + `chmod 700` on the leaf directory can't paper over it.
  mkdir -p "$HOME/.config"
  chmod 500 "$HOME/.config"
  run configure_codex
  chmod 700 "$HOME/.config" # allow teardown to clean up regardless of outcome
  [ "$status" -ne 0 ]
}

@test "configure_codex fails loudly when codex mcp add fails" {
  write_mock codex
  echo 1 > "$TMP/codex-exit-mcp-add"
  run configure_codex
  [ "$status" -ne 0 ]
  [[ "$output" == *"codex mcp add"*"failed"* ]]
}

@test "check_codex fails when the token file has the wrong mode" {
  write_mock codex
  configure_codex
  chmod 644 "$CODEX_ENV_FILE"
  run check_codex
  [ "$status" -ne 0 ]
  [[ "$output" == *"expected 600"* ]]
}

@test "check_codex fails when a shell rc block is missing" {
  write_mock codex
  configure_codex
  remove_rc_block "$HOME/.profile"
  run check_codex
  [ "$status" -ne 0 ]
  [[ "$output" == *".profile does not source"* ]]
}

@test "remove_codex removes the token file and both rc blocks" {
  write_mock codex
  configure_codex
  run remove_codex
  [ "$status" -eq 0 ]
  [ ! -f "$CODEX_ENV_FILE" ]
  run grep -qF "$MARKER_BEGIN" "$HOME/.bashrc"
  [ "$status" -ne 0 ]
}

@test "json_string produces valid, correctly-escaped JSON" {
  result="$(json_string 'value with "quotes" and \backslash')"
  echo "$result" | jq -e . > /dev/null
  [ "$(echo "$result" | jq -r .)" = 'value with "quotes" and \backslash' ]
}

@test "configure_antigravity skips without a display session" {
  write_mock antigravity
  unset DISPLAY WAYLAND_DISPLAY
  run configure_antigravity
  [ "$status" -eq 0 ]
  [[ "$output" == *"no DISPLAY"* ]]
  run grep -q antigravity "$CALL_LOG"
  [ "$status" -ne 0 ]
}

@test "configure_antigravity invokes --add-mcp with an http server definition when DISPLAY is set" {
  write_mock antigravity
  export DISPLAY=:0
  run configure_antigravity
  [ "$status" -eq 0 ]
  grep -q 'antigravity --add-mcp' "$CALL_LOG"
  grep -q '"type":"http"' "$CALL_LOG"
  grep -q '"url":"http://127.0.0.1:8765/mcp"' "$CALL_LOG"
}

@test "remove_antigravity deletes only the mempalace entry, preserving other servers" {
  local config_path
  config_path="$(antigravity_mcp_config_path)"
  mkdir -p "$(dirname "$config_path")"
  cat > "$config_path" << 'JSON'
{"servers":{"mempalace":{"type":"http","url":"http://old"},"other":{"type":"http","url":"http://keep-me"}}}
JSON
  run remove_antigravity
  [ "$status" -eq 0 ]
  run jq -e '.servers.mempalace' "$config_path"
  [ "$status" -ne 0 ]
  jq -e '.servers.other' "$config_path" > /dev/null
}

@test "remove_antigravity fails and leaves the original file untouched on malformed JSON" {
  local config_path
  config_path="$(antigravity_mcp_config_path)"
  mkdir -p "$(dirname "$config_path")"
  printf '{not valid json' > "$config_path"
  run remove_antigravity
  [ "$status" -ne 0 ]
  [ "$(cat "$config_path")" = '{not valid json' ]
}

@test "remove_antigravity is a no-op when no mcp.json exists" {
  run remove_antigravity
  [ "$status" -eq 0 ]
  [[ "$output" == *"nothing to remove"* ]]
}
