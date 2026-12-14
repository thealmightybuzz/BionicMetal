# BionicMetal

**Version 2.1.0** · [Changelog](CHANGELOG.md) · MIT License

A Metal-optimized, Bionic-style agent app for macOS. GPU-first rendering
(solid black canvas + CoreText transcript atlas), a native tool-calling agent
loop against LM Studio, and workspace-local session persistence.

**Status:** v2.1.0 — all milestone foundations complete (see `docs/PLAN.md`).

## Requirements

- macOS 14+ (Apple Silicon recommended)
- Command Line Tools (full Xcode not required)
- LM Studio with a chat model served on `http://127.0.0.1:1234/v1`

## Build & run

```bash
swift build                 # debug build
.build/debug/BionicMetal    # launch the app window

scripts/make_app.sh         # release .app bundle with icon
open BionicMetal.app
```

## Verification modes (headless)

```bash
.build/debug/BionicMetal --selftest     # GPU render + chat core + tool sandbox checks
.build/debug/BionicMetal --perf         # M4 render budget (120 frames @ 1024x768)
.build/debug/BionicMetal --chat-ping    # live SSE round-trip against LM Studio
.build/debug/BionicMetal --agent-ping   # live tool-calling agent loop
.build/debug/BionicMetal --workspaces  # discovered workspace registry (JSON)
```

## Features

- **Rendering:** SwiftUI + MTKView at 120 fps **while streaming**, switching to
  on-demand redraw when idle (**0% CPU at rest**) on a **solid black background
  with a high-contrast palette** (white/cyan/amber); **build-time-compiled
  `default.metallib`** (Xcode Metal toolchain; runtime-source fallback when the
  metallib is absent) with the pipeline cached in an **MTLBinaryArchive**;
  CoreText transcript into a texture with 30 Hz coalesced rebuilds,
  append-friendly digest and vertical scrolling.
- **Apple Silicon optimized:** arm64-only `-Ounchecked` release, dead-strip +`strip -x`
  bundle (701 KB binary), unified-memory shared textures, one pipeline shared by
  all panes/windows. See `docs/OPTIMIZATIONS.md`.
- **Token-aware window:** transcript assembly budgets with the model's real
  **byte-level BPE tokenizer** (loaded from LM Studio's `tokenizer.json`;
  heuristic fallback while loading), keeping ~100k tokens and dropping whole
  oldest messages with an "earlier context trimmed" marker; streaming
  re-renders only the growing message (incremental).
- **Window tabs & panes:** native macOS window tabbing (`⌘T` New Tab, File ▸
  New Window, Window ▸ Merge All Windows) plus **side-by-side chat panes**
  (top-bar split toggle; each pane is an independent session). A shared write
  queue + on-disk index merge keep tabbed windows/panes from clobbering each
  other's history.
- **Markdown viewer:** built-in browser for workspace `.md` files (top-bar
  button or `⇧⌘M`) with rendered headings/lists/code via the app's own markdown
  renderer, plus an Open… panel for arbitrary files (2 MB cap).
- **Skills manager:** top-bar wand (or `⇧⌘K`) lists every installed global and
  project skill, shows its metadata, and edits supported settings in place:
  agent auto-invocation and user-invocation toggles (rewrite `SKILL.md` front
  matter) plus a validated JSON editor for skills that ship config files
  (e.g. model-router's `config.json`/`registry.json`).
- **Bionic project import:** the folder chip menu lists projects that already
  exist in LM Studio Bionic on this machine and switches the workspace folder.
- **Thinking indicator:** animated pulsing dots + spinner with live status while
  the model streams or runs tools (and a yellow-bordered approval card when a
  gated tool awaits your decision).
- **Live RAM readout:** bottom-right status strip shows the app's physical
  memory footprint (`task_vm_info.phys_footprint`, same metric as `footprint`),
  refreshed every 3 s; also reported by `--selftest` (`memory_footprint_mb`).
- **Agent loop:** native OpenAI `tool_calls` streaming; tools `list_dir`,
  `read_file` (auto-approved) and `write_file`, `run_shell` (require explicit
  approval). Paths are sandboxed to the workspace; timed-out shell commands
  kill their whole descendant process tree.
- **Providers:** LM Studio models (local **and LM Link remote**, both served by
  the LM Studio API) plus a **cloud provider (Gemini free tier)**. Grouped model
  menu, per-session reasoning level, Settings sheet for the server base URL.
- **Remote workspaces:** switcher for **LM Link devices** (discovered via
  `lms link status --json`; DeviceB filtered per user policy), **custom
  remote LM Studio endpoints** (probed online + model count), and **remote
  Bionic machines over SSH** (`user@host:path`). SSH workspaces get a file
  browser/editor with save, a remote command runner, and agent tools
  (`list_dir`/`read_file`/`write_file`/`run_shell`) that execute on the remote
  machine with the same approval gates. Sessions are stored per workspace.
- **Chat core:** SSE streaming from both providers, stop/regenerate, minimal
  markdown (headings, bullets, fenced code, quotes).
- **Sessions:** workspace-local persistence in `.bionic-metal/` (session index +
  per-session JSON); workspace label shown in the top bar.
- **Polish:** app icon, crash logs at `~/Library/Logs/BionicMetal/`.

## Environment overrides

- `BIONIC_METAL_WORKSPACE=/path` — workspace root for the agent sandbox and
  session storage (defaults to the launch directory).
- Standalone `BionicMetal` binary: place `default.metallib` beside it for
  build-time shaders; otherwise it compiles the embedded MSL at launch.
- `BIONIC_METAL_BASE_URL` — LM Studio OpenAI-compatible base URL (default
  `http://127.0.0.1:1234/v1`; also editable in Settings).
- `GEMINI_API_KEY` — enables the cloud provider; falls back to the model-router
  skill's bundled key if present.

## Known limitations

- HTTP-only remote workspaces are chat-only; add them as SSH workspaces to
  browse/edit files and run agent tools remotely. SSH requires Remote Login on
  the other Mac and key-based auth (BatchMode; no password prompts).
- Token budgeting is only as accurate as the loaded model's tokenizer; models
  without a local `tokenizer.json` fall back to a heuristic estimate, and the
  renderer keeps an 800k-character safety cap.
- Tabs are native window tabs; there is no per-pane session tab strip, and the
  markdown viewer only renders Markdown (no PDF/image previews).
- Notarization/signing are ad-hoc placeholders.

## Versioning & releases

- `VERSION` holds the current SemVer; `scripts/make_app.sh` stamps it into the
  app's `Info.plist` (`CFBundleShortVersionString` + build number).
- `scripts/bump_version.sh [patch|minor|major]` bumps `VERSION` and inserts a
  new section in [CHANGELOG.md](CHANGELOG.md). Fill in the notes, then build.
- CI (`.github/workflows/ci.yml`) builds and runs the headless `--selftest` and
  `--skills-test` on every push and pull request.

## Configuration & privacy

- `GEMINI_API_KEY` enables the cloud provider; alternatively create
  `config.json` (`{"api_key": "..."}`) beside the binary. **Never commit it**
  (gitignored by default).
- `BIONIC_METAL_EXCLUDE_DEVICES=name1,name2` hides matching LM Link devices from
  the workspace switcher (substring match, comma separated).
- Session/workspace data lives under `.bionic-metal/` in the chosen workspace and
  is never published.

## Development docs

- `docs/PLAN.md` — milestones and delegate-poll decision log
- `docs/DATA-M0.md` … `docs/DATA-M2.md`, `docs/DATA-M3-M5.md` — collected data
- `docs/EVALUATION.md` — v1.0 audit scores, applied fixes, verification matrix
- `docs/OPTIMIZATIONS.md` — Apple Silicon optimization pass + Xcode migration path
- `docs/RAM-COMPARISON.md` — measured memory vs LM Studio Bionic
- `docs/perf/` — archived perf runs
- `docs/RELEASE-CHECKLIST.md` — release process
