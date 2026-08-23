# MemPalace Frontier CLI Config

![License](https://img.shields.io/badge/license-Apache--2.0-blue)
![Platform](https://img.shields.io/badge/platform-Linux-lightgrey)
![Tested on](https://img.shields.io/badge/tested%20on-Ubuntu%2024.04-orange)
![CI](https://github.com/christopherpaquin/MemPalace-Frontier-CLI-Config/actions/workflows/ci.yaml/badge.svg)

Registers [MemPalace](https://github.com/mempalace/mempalace)'s HTTP MCP
memory server with the frontier-model CLI coding agents on this
workstation — **Claude Code**, **Codex CLI**, and **Antigravity** — so each
one has the same persistent memory available as a tool, without touching
model routing or inference.

## 📋 Contents

- [🎯 Overview](#-overview)
- [🏗️ Architecture](#️-architecture)
- [📦 Requirements](#-requirements)
- [🚀 Installation](#-installation)
- [🗑️ Uninstall](#️-uninstall)
- [💬 Usage](#-usage)
- [⚙️ Configuration](#️-configuration)
- [🏥 Health check](#-health-check)
- [🔒 Security notes](#-security-notes)
- [🛠️ Troubleshooting](#️-troubleshooting)
- [⚠️ Known limitations](#️-known-limitations)
- [📄 License](#-license)

---

## 🎯 Overview

- **What this repo does**: wires MemPalace's `mempalace serve` HTTP MCP
  endpoint into Claude Code, Codex CLI, and Antigravity as an MCP server
  named `mempalace`, using each tool's own native CLI mechanism for
  registering MCP servers.
- **What this repo does not do**: deploy or modify MemPalace itself (that's
  [`Mempalace-Containerized-Local-Lab`](https://github.com/christopherpaquin/Mempalace-Containerized-Local-Lab)),
  install or configure the three CLIs themselves, or touch model/inference
  routing. Claude Code, Codex, and Antigravity keep using their own frontier
  models — MemPalace is added purely as a memory tool alongside that.
- **Hermes is deliberately out of scope here.** Hermes has no documented
  MCP-server mode (see
  [Mempalace-Containerized-Local-Lab's README](https://github.com/christopherpaquin/Mempalace-Containerized-Local-Lab#-troubleshooting)),
  so there's nothing MCP-shaped to wire these frontier CLIs into. Hermes's
  own dashboard at `:9119` remains a separate, directly-used tool.

## 🏗️ Architecture

```text
┌──────────────┐     ┌──────────────┐     ┌──────────────┐
│ Claude Code  │     │  Codex CLI   │     │ Antigravity  │
└──────┬───────┘     └──────┬───────┘     └──────┬───────┘
       │  claude mcp add    │  codex mcp add      │  --add-mcp
       │  (--transport http)│  (--url + bearer)   │  (http server def)
       └─────────────────────────┼─────────────────────────┘
                                 ▼
                  ┌───────────────────────────────┐
                  │  MemPalace HTTP MCP endpoint   │
                  │  (external service, this repo  │
                  │   does not deploy it)          │
                  └───────────────────────────────┘
```

Each CLI keeps its own model/provider configuration untouched. Only the MCP
memory connection is added.

## 📦 Requirements

- ✅ Linux workstation with at least one of `claude`, `codex`, or
  `antigravity` on `PATH` (any missing tool is skipped, not a failure)
- ✅ A running MemPalace HTTP MCP server, reachable from this workstation
  (see [Mempalace-Containerized-Local-Lab](https://github.com/christopherpaquin/Mempalace-Containerized-Local-Lab))
- ✅ `curl` (used by `healthcheck.sh`)
- ✅ `jq` (used by Antigravity's `uninstall.sh` cleanup path; optional
  otherwise)
- ✅ `bats-core` to run `tests/` locally (not required to run `install.sh`)

## 🚀 Installation

```bash
git clone https://github.com/christopherpaquin/MemPalace-Frontier-CLI-Config.git
cd MemPalace-Frontier-CLI-Config
cp .env-template .env
$EDITOR .env
./install.sh
```

Idempotent — safe to re-run. Each configurator converges to the desired
state (removes and re-adds its own `mempalace` MCP entry) instead of
duplicating registrations. It:

- [x] Resolves `MEMPALACE_MCP_HTTP_TOKEN` from `.env`, or auto-reads it from
      a sibling `Mempalace-Containerized-Local-Lab` checkout when left blank.
- [x] Registers `mempalace` as an HTTP MCP server in Claude Code via
      `claude mcp add`, at the scope configured in `.env`.
- [x] Registers `mempalace` in Codex CLI via `codex mcp add --url ...
      --bearer-token-env-var`, and writes the token to a dedicated
      `~/.config/mempalace/mcp.env` sourced from `~/.bashrc` / `~/.profile`
      (Codex reads the bearer token from the process environment at
      startup, not from `config.toml` — see
      [Security notes](#-security-notes)).
- [x] Registers `mempalace` in Antigravity via `antigravity --add-mcp`.
- [x] Skips any of the three CLIs that isn't installed, without failing the
      run.

## 🗑️ Uninstall

```bash
./uninstall.sh
```

Removes the `mempalace` MCP registration from each CLI, the Codex token env
file, and the shell rc blocks that source it. Does not touch MemPalace
itself — that's a separate, externally deployed service outside this
repo's scope.

## 💬 Usage

After `./install.sh`, each CLI's memory tool is available immediately
except Codex, which needs a fresh shell (or `source ~/.bashrc`) so
`MEMPALACE_MCP_HTTP_TOKEN` is present in its environment:

```bash
claude    # mempalace MCP tools available immediately
antigravity  # mempalace MCP tools available after restarting the app
source ~/.bashrc && codex   # or open a new terminal
```

## ⚙️ Configuration

All settings live in `.env` (copied from `.env-template`, never committed):

| Variable | Purpose | Default |
| --- | --- | --- |
| `MEMPALACE_MCP_URL` | MemPalace's HTTP MCP endpoint | `http://127.0.0.1:8765/mcp` |
| `MEMPALACE_MCP_HTTP_TOKEN` | Bearer token for `MEMPALACE_MCP_URL` | blank — auto-read from `MEMPALACE_SOURCE_ENV` |
| `MEMPALACE_SOURCE_ENV` | Sibling repo `.env` to read the token from when blank above | `~/Workspace/Git/Mempalace-Containerized-Local-Lab/.env` |
| `CONFIGURE_CLAUDE` / `CONFIGURE_CODEX` / `CONFIGURE_ANTIGRAVITY` | Toggle each CLI | `true` |
| `CLAUDE_MCP_SCOPE` | `local` or `user` — see [Security notes](#-security-notes) for why `project` is refused | `user` |

## 🏥 Health check

```bash
./healthcheck.sh
```

Verifies MemPalace itself is reachable and authenticated (a real
`tools/call` request, not just a TCP connect), then verifies each
configured CLI actually has the `mempalace` entry registered — not merely
that `install.sh` exited `0`.

## 🔒 Security notes

- `MEMPALACE_MCP_HTTP_TOKEN` is never printed, logged, or committed. `.env`
  is gitignored; `.env-template` only ever holds placeholders.
- Claude Code stores the bearer token as a literal header value
  (`claude mcp add --header`) — this matches MemPalace's own documented
  integration instructions; there is no env-var-reference alternative in
  Claude Code's current MCP config schema. `local` scope keeps that literal
  token in `~/.claude.json` (user-only, never committed). `user` scope
  (the default here) does the same at the user-config level. **`project`
  scope is deliberately refused** (`validate_env` in `scripts/common.sh`
  rejects it) because it writes to `.mcp.json` in the project root — a file
  meant to be checked into version control and shared with a team, which
  would commit a live bearer token. Don't work around this by hand-running
  `claude mcp add -s project`.
- Codex CLI deliberately does **not** store the token in `~/.codex/config.toml`.
  It reads it from the `MEMPALACE_MCP_HTTP_TOKEN` environment variable at
  startup (`--bearer-token-env-var`), so this repo writes it once to a
  0600 file (`~/.config/mempalace/mcp.env`) instead of embedding it in
  version-controlled or otherwise-shared config.
- Antigravity's `--add-mcp` embeds the header value directly in
  `~/.config/Antigravity/User/mcp.json` (same tradeoff as Claude Code
  above, inferred from VS Code's mcp.json convention — see
  [Known limitations](#️-known-limitations)).

## 🛠️ Troubleshooting

- **`MEMPALACE_MCP_HTTP_TOKEN is blank and MEMPALACE_SOURCE_ENV ... does
  not exist`**: either set the token directly in `.env`, or point
  `MEMPALACE_SOURCE_ENV` at a real `Mempalace-Containerized-Local-Lab`
  checkout on this host.
- **Codex can't reach `mempalace`**: confirm `MEMPALACE_MCP_HTTP_TOKEN` is
  actually in Codex's environment — `echo $MEMPALACE_MCP_HTTP_TOKEN` in the
  same shell you're launching `codex` from. If empty, open a new shell or
  `source ~/.bashrc`.
- **Antigravity shows no `mempalace` server**: `--add-mcp` needs a display
  session; `install.sh` skips it and warns if `$DISPLAY`/`$WAYLAND_DISPLAY`
  is unset (e.g. a headless remote-control session). Re-run from a desktop
  terminal. Then confirm via Settings → MCP Servers inside the app.
- **`./healthcheck.sh` reports MemPalace unreachable**: confirm the
  MemPalace stack itself is up (`./mempalace-ctl.sh status` in
  `Mempalace-Containerized-Local-Lab`) before assuming this repo's
  configuration is at fault.

## ⚠️ Known limitations

- Antigravity's `--add-mcp` JSON schema (`"type": "http"`, `"url"`,
  `"headers"`) is inferred from VS Code's own `mcp.json` convention, which
  Antigravity inherits as a fork — Antigravity itself publishes no CLI
  docs beyond the generic `--help` example. Always confirm the result in
  Settings → MCP Servers after running `install.sh`; `./healthcheck.sh`'s
  Antigravity check greps the inferred config path
  (`~/.config/Antigravity/User/mcp.json`) rather than querying the app
  directly, for the same reason.
- Antigravity has no CLI flag to remove or list MCP servers, so
  `uninstall.sh` edits `mcp.json` directly with `jq` (skipped with a
  warning if `jq` isn't installed).
- Claude Code's `-H/--header` value is stored as a literal string in
  `~/.claude.json`; there's currently no supported way to reference an
  environment variable instead, so the token is not secret-free there the
  way it is for Codex.

## 📄 License

Apache-2.0 — see [`LICENSE`](LICENSE).
