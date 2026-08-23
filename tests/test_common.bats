#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

setup() {
  REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
  TMP="$(mktemp -d)"
  # shellcheck source=scripts/common.sh
  source "$REPO_ROOT/scripts/common.sh"
}

teardown() {
  rm -rf "$TMP"
}

@test "set_defaults populates every allowed key" {
  set_defaults
  for key in MEMPALACE_MCP_URL MEMPALACE_MCP_HTTP_TOKEN MEMPALACE_SOURCE_ENV \
    CONFIGURE_CLAUDE CONFIGURE_CODEX CONFIGURE_ANTIGRAVITY CLAUDE_MCP_SCOPE; do
    allowed_env_key "$key"
  done
}

@test "allowed_env_key rejects unknown keys" {
  run allowed_env_key "SOME_RANDOM_KEY"
  [ "$status" -ne 0 ]
}

@test "load_env parses KEY=value and rejects malformed lines" {
  ENV_FILE="$TMP/env-good"
  cat > "$ENV_FILE" << 'EOF'
# comment
MEMPALACE_MCP_URL=http://127.0.0.1:8765/mcp
CONFIGURE_CLAUDE=true
EOF
  load_env
  [ "$MEMPALACE_MCP_URL" = "http://127.0.0.1:8765/mcp" ]
  [ "$CONFIGURE_CLAUDE" = "true" ]
}

@test "load_env dies on an unsupported key" {
  ENV_FILE="$TMP/env-bad-key"
  echo "NOT_A_REAL_SETTING=1" > "$ENV_FILE"
  run load_env
  [ "$status" -ne 0 ]
  [[ "$output" == *"unsupported setting"* ]]
}

@test "load_env dies on a malformed line" {
  ENV_FILE="$TMP/env-malformed"
  echo "this is not key=value" > "$ENV_FILE"
  run load_env
  [ "$status" -ne 0 ]
  [[ "$output" == *"expected KEY=value"* ]]
}

@test "validate_env accepts the defaults" {
  set_defaults
  validate_env
}

@test "validate_env rejects a non-http MEMPALACE_MCP_URL" {
  set_defaults
  MEMPALACE_MCP_URL="not-a-url"
  run validate_env
  [ "$status" -ne 0 ]
}

@test "validate_env rejects an invalid CLAUDE_MCP_SCOPE" {
  set_defaults
  CLAUDE_MCP_SCOPE="global"
  run validate_env
  [ "$status" -ne 0 ]
}

@test "validate_env refuses CLAUDE_MCP_SCOPE=project (would commit the bearer token)" {
  set_defaults
  CLAUDE_MCP_SCOPE="project"
  run validate_env
  [ "$status" -ne 0 ]
  [[ "$output" == *"refused"* ]]
}

@test "resolve_token reads the token from MEMPALACE_SOURCE_ENV when blank" {
  set_defaults
  MEMPALACE_MCP_HTTP_TOKEN=""
  MEMPALACE_SOURCE_ENV="$TMP/sibling.env"
  echo "MEMPALACE_MCP_HTTP_TOKEN=secret-token-value" > "$MEMPALACE_SOURCE_ENV" # pragma: allowlist secret
  resolve_token
  [ "$MEMPALACE_MCP_HTTP_TOKEN" = "secret-token-value" ]
}

@test "resolve_token dies when no token is available anywhere" {
  set_defaults
  MEMPALACE_MCP_HTTP_TOKEN=""
  MEMPALACE_SOURCE_ENV="$TMP/does-not-exist.env"
  run resolve_token
  [ "$status" -ne 0 ]
}

@test "ensure_rc_block is idempotent and does not duplicate on re-run" {
  local rc="$TMP/rc"
  echo "existing user content" > "$rc"
  ensure_rc_block "$rc" "export FOO=bar"
  ensure_rc_block "$rc" "export FOO=bar"
  [ "$(grep -c 'export FOO=bar' "$rc")" -eq 1 ]
  [ "$(grep -c 'existing user content' "$rc")" -eq 1 ]
}

@test "ensure_rc_block replaces stale block content on re-run" {
  local rc="$TMP/rc"
  ensure_rc_block "$rc" "export FOO=old"
  ensure_rc_block "$rc" "export FOO=new"
  grep -q "export FOO=new" "$rc"
  run ! grep -q "export FOO=old" "$rc"
}

@test "remove_rc_block removes exactly the managed block" {
  local rc="$TMP/rc"
  echo "keep me" > "$rc"
  ensure_rc_block "$rc" "export FOO=bar"
  remove_rc_block "$rc"
  grep -q "keep me" "$rc"
  run ! grep -q "export FOO=bar" "$rc"
  run ! grep -qF "$MARKER_BEGIN" "$rc"
}

@test "remove_rc_block is a no-op on a file with no managed block" {
  local rc="$TMP/rc"
  echo "untouched" > "$rc"
  remove_rc_block "$rc"
  [ "$(cat "$rc")" = "untouched" ]
}
