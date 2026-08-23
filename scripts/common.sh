#!/usr/bin/env bash
# Shared helpers for install.sh, uninstall.sh, and healthcheck.sh.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="${ENV_FILE:-$REPO_ROOT/.env}"
MARKER_BEGIN="# >>> mempalace-frontier-cli-config >>>"
MARKER_END="# <<< mempalace-frontier-cli-config <<<"
# shellcheck disable=SC2034 # used by scripts/configure-codex.sh, sourced separately
CODEX_ENV_FILE="$HOME/.config/mempalace/mcp.env"

info() { printf '[INFO] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*" >&2; }
error() { printf '[FAIL] %s\n' "$*" >&2; }
die() {
  error "$*"
  exit 1
}

is_true() {
  case "${1,,}" in true | yes | 1) return 0 ;; *) return 1 ;; esac
}

confirm() {
  local prompt="$1" reply
  read -r -p "$prompt [y/N] " reply
  [[ "${reply,,}" == y || "${reply,,}" == yes ]]
}

command_path() { command -v "$1" 2> /dev/null || true; }

# Loads .env into the current shell. Rejects unknown keys so a typo doesn't
# silently do nothing.
load_env() {
  [[ -f "$ENV_FILE" ]] || die "$ENV_FILE not found; copy .env-template to .env and review it"
  local line key value lineno=0
  while IFS= read -r line || [[ -n "$line" ]]; do
    lineno=$((lineno + 1))
    line="${line%$'\r'}"
    [[ "$line" =~ ^[[:space:]]*$ || "$line" =~ ^[[:space:]]*# ]] && continue
    if [[ ! "$line" =~ ^[[:space:]]*([A-Z][A-Z0-9_]*)=(.*)$ ]]; then
      die "$ENV_FILE:$lineno: expected KEY=value"
    fi
    key="${BASH_REMATCH[1]}"
    value="${BASH_REMATCH[2]}"
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"
    if [[ "$value" =~ ^\"(.*)\"$ || "$value" =~ ^\'(.*)\'$ ]]; then value="${BASH_REMATCH[1]}"; fi
    allowed_env_key "$key" || die "$ENV_FILE:$lineno: unsupported setting $key"
    printf -v "$key" '%s' "$value"
  done < "$ENV_FILE"
}

allowed_env_key() {
  case "$1" in
    MEMPALACE_MCP_URL | MEMPALACE_MCP_HTTP_TOKEN | MEMPALACE_SOURCE_ENV | \
      CONFIGURE_CLAUDE | CONFIGURE_CODEX | CONFIGURE_ANTIGRAVITY | CLAUDE_MCP_SCOPE) return 0 ;;
    *) return 1 ;;
  esac
}

# shellcheck disable=SC2034 # CONFIGURE_* / CLAUDE_MCP_SCOPE are read by the
# configure-*.sh files and install.sh/uninstall.sh/healthcheck.sh, all sourced separately
set_defaults() {
  MEMPALACE_MCP_URL="http://127.0.0.1:8765/mcp"
  MEMPALACE_MCP_HTTP_TOKEN=""
  MEMPALACE_SOURCE_ENV="$HOME/Workspace/Git/Mempalace-Containerized-Local-Lab/.env"
  CONFIGURE_CLAUDE=true
  CONFIGURE_CODEX=true
  CONFIGURE_ANTIGRAVITY=true
  CLAUDE_MCP_SCOPE=user
}

# Resolves MEMPALACE_MCP_HTTP_TOKEN: uses the value from .env if set,
# otherwise reads it from a sibling Mempalace-Containerized-Local-Lab
# checkout's own .env (same host as the MemPalace server).
resolve_token() {
  [[ -n "$MEMPALACE_MCP_HTTP_TOKEN" ]] && return 0
  [[ -n "$MEMPALACE_SOURCE_ENV" && -f "$MEMPALACE_SOURCE_ENV" ]] ||
    die "MEMPALACE_MCP_HTTP_TOKEN is blank and MEMPALACE_SOURCE_ENV ($MEMPALACE_SOURCE_ENV) does not exist; set one of them in $ENV_FILE"
  local line
  line="$(grep -m1 '^MEMPALACE_MCP_HTTP_TOKEN=' "$MEMPALACE_SOURCE_ENV" || true)"
  [[ -n "$line" ]] || die "MEMPALACE_MCP_HTTP_TOKEN not found in $MEMPALACE_SOURCE_ENV"
  MEMPALACE_MCP_HTTP_TOKEN="${line#MEMPALACE_MCP_HTTP_TOKEN=}"
  [[ -n "$MEMPALACE_MCP_HTTP_TOKEN" ]] || die "MEMPALACE_MCP_HTTP_TOKEN in $MEMPALACE_SOURCE_ENV is empty"
  info "Read MEMPALACE_MCP_HTTP_TOKEN from $MEMPALACE_SOURCE_ENV"
}

validate_env() {
  local name
  for name in CONFIGURE_CLAUDE CONFIGURE_CODEX CONFIGURE_ANTIGRAVITY; do
    case "${!name,,}" in true | false | yes | no | 1 | 0) ;; *) die "$name must be true or false" ;; esac
  done
  [[ "$MEMPALACE_MCP_URL" =~ ^https?://[^[:space:]]+$ ]] || die "MEMPALACE_MCP_URL must be an http(s) URL"
  # "project" scope is deliberately unsupported: claude mcp add stores the
  # literal bearer token in the header, and project scope writes to
  # .mcp.json, a file meant to be checked into version control and shared
  # with a team -- that would commit a live credential.
  [[ "$CLAUDE_MCP_SCOPE" =~ ^(local|user)$ ]] ||
    die "CLAUDE_MCP_SCOPE must be local or user ('project' is refused: it would write the literal MemPalace bearer token into version-controlled .mcp.json)"
}

# Idempotently ensures a marker-delimited block exists in a shell rc file.
# Safe to re-run: replaces the previous block instead of duplicating it.
ensure_rc_block() {
  local rc_file="$1" body="$2" temp
  [[ -e "$rc_file" ]] || : > "$rc_file"
  temp="$(mktemp "${rc_file}.XXXXXX")"
  if grep -qF "$MARKER_BEGIN" "$rc_file" 2> /dev/null; then
    awk -v begin="$MARKER_BEGIN" -v end="$MARKER_END" '
      $0 == begin { skip = 1 }
      !skip { print }
      $0 == end { skip = 0 }
    ' "$rc_file" > "$temp"
  else
    cp "$rc_file" "$temp"
  fi
  {
    cat "$temp"
    printf '%s\n%s\n%s\n' "$MARKER_BEGIN" "$body" "$MARKER_END"
  } > "${temp}.new"
  mv "${temp}.new" "$rc_file"
  rm -f "$temp"
}

# Removes the marker-delimited block from a shell rc file, if present.
remove_rc_block() {
  local rc_file="$1" temp
  [[ -f "$rc_file" ]] || return 0
  grep -qF "$MARKER_BEGIN" "$rc_file" || return 0
  temp="$(mktemp "${rc_file}.XXXXXX")"
  awk -v begin="$MARKER_BEGIN" -v end="$MARKER_END" '
    $0 == begin { skip = 1; next }
    $0 == end { skip = 0; next }
    !skip { print }
  ' "$rc_file" > "$temp"
  mv "$temp" "$rc_file"
}
