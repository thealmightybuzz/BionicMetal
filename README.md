# BionicMetal

**Version 0.24.0** · [Instruction guide](GUIDE.md) · [Changelog](CHANGELOG.md) · MIT License

## Disclaimer

This project is built and maintained mostly by AI agents working under human
direction. Its code, documentation, and behavior may contain errors that
automated checks missed. Do not trust BionicMetal for important tasks without
constant monitoring and verification against other sources: review tool-call
approvals carefully, keep backups of important work, and cross-check outputs
before acting on them.

RESTRICTED SECTION (human notes)

I mostly code 8-bit machines these days and haven't compiled a C program in 20 years. I do make some changes as I see mistakes or optimizations, but generally rely on model-cross checking and careful, modular design choices when building to avoid serious issues. Like any software, it relies on competent, vigilant users. Do not trust this software and watch what it does!

END RESTRICTED SECTION

## How it compares

BionicMetal is a lightweight alternative that sits alongside the LM Studio
ecosystem rather than replacing it: it drives the LM Studio runtime you
already have, adds its own agent tools, deep research, and multi-source model
routing, and stays out of the way otherwise.

| | **BionicMetal** | **LM Studio Bionic** | **LM Studio** |
| --- | --- | --- | --- |
| Focus | Lightweight agent workspace: chat, tools, research | Full agentic suite: code, documents, productivity | Model runtime, downloads and chat |
| Platforms | macOS 14+, Apple Silicon | macOS, Windows | macOS, Windows, Linux |
| Local models (LM Studio runtime) | ✓ | ✓ | ✓ |
| In-app model download | — | ✓ | ✓ |
| Remote models via LM Link | ✓ | ✓ | ✓ |
| Custom endpoints & SSH workspaces | ✓ | — | — |
| Cloud models | Gemini free/paid with quota ledger and cost tracking | Secure Cloud frontier open models (ZDR) | — |
| Agent tool calls | ✓ file/shell tools with Automatic, Ask, or Model-check approval | ✓ full agent with code and document editing | — |
| Deep Research (multi-agent, cited reports) | ✓ | — | — |
| Document / slide / spreadsheet creation | — | ✓ | Chat with documents (RAG) |
| Voice input transcription | — | ✓ (local) | — |
| MCP servers | — | ✓ | ✓ |
| Bionic skills | ✓ manager included | ✓ | — |
| Local server control panel | ✓ start/stop, load/unload | — | It is the server |

*Comparison reflects publicly documented capabilities as of December 2026 and
may lag upstream changes. “—” means the capability is not part of that app.*

### RAM usage on one machine

Measured December 2026 on a single Apple Silicon Mac, with both apps pointed at
the same locally served model (`google/gemma-4-e4b`, 6.9 GB) through the same
OpenAI-compatible endpoint. Model weights live in shared accelerator memory and
count toward neither app; figures are macOS physical-memory attribution (the
metric Activity Monitor reports), cross-checked against BionicMetal's built-in
RAM readout, which agreed within ~1 MB.

| | **BionicMetal** | **LM Studio Bionic** |
| --- | --- | --- |
| App processes | 1 native process | 9 (main, renderer, GPU helper, background services) |
| Idle physical memory | ~90 MB | ~290 MB main process; ~1.7 GB full app tree¹ |
| During a streamed reply | ~133 MB peak, back to ~90 MB after | not separately measured¹ |

¹ Bionic's processes were measured while an active agent session was running,
so its totals include live-session overhead; the multi-process architecture is
inherent to the app. Single-model spot check on one machine — representative,
not an exhaustive benchmark.

For the same local model, BionicMetal's client footprint is roughly an order of
magnitude smaller than LM Studio Bionic's full application footprint.

## Requirements

- macOS 14+ on Apple Silicon
- Command Line Tools (full Xcode optional — it enables precompiled shaders)
- LM Studio with a chat model served on `http://127.0.0.1:1234/v1`

## Build & run

```bash
swift build                 # debug build
.build/debug/BionicMetal    # launch the app window

scripts/make_app.sh         # release .app bundle with icon
open BionicMetal.app

scripts/make_dmg.sh         # distributable DMG with an Applications shortcut
```

Optional: `scripts/build_metallib.sh` compiles `scripts/Shaders.metal` into a
`default.metallib` that the app prefers over its embedded shader source.

## Features

- **Rendering:** SwiftUI + MTKView at 120 fps while streaming, switching to
  on-demand redraw when idle (0% CPU at rest) on a solid black background with
  a high-contrast palette (white/cyan/amber). CoreText transcript rendered into
  a texture with 30 Hz coalesced rebuilds, an append-friendly digest and
  vertical scrolling.
- **Apple Silicon optimized:** arm64-only `-O` release, dead-strip +
  `strip -x` bundle, unified-memory shared textures, one pipeline shared by all
  panes and windows.
- **Token-aware window:** transcript assembly budgets with the model's real
  byte-level BPE tokenizer (loaded from LM Studio's `tokenizer.json`; heuristic
  fallback while loading), keeping ~100k tokens and dropping whole oldest
  messages with an "earlier context trimmed" marker. Streaming re-renders only
  the growing message.
- **Window tabs & panes:** native macOS window tabbing (`⌘T` New Tab; Window ▸
  Merge All Windows) plus side-by-side chat panes from the top-bar split
  toggle; each pane is an independent session. A shared write queue and on-disk
  index merge keep tabbed windows and panes from clobbering each other's
  history.
- **Markdown viewer:** built-in browser for workspace `.md` files (Tools menu
  or `⇧⌘M`) with rendered headings, lists and code, plus an Open… panel for
  arbitrary files (2 MB cap).
- **Skills manager:** Tools menu or `⇧⌘K` lists every skill Bionic can see —
  installed in `~/.lmstudio/skills`, bundled with LM Studio Bionic, and project
  skills from the workspace folder (`skills/` or `.agents/skills`) — shows its
  metadata, and edits supported settings in place: agent auto-invocation and
  user-invocation toggles (written to `SKILL.md` front matter) plus a validated
  JSON editor for skills that ship config files. The list re-scans when the page
  opens, so skills installed elsewhere appear without restarting.
- **Bionic project import:** the folder chip menu lists projects that already
  exist in LM Studio Bionic on this machine and switches the workspace folder.
- **Thinking indicator:** animated pulsing dots and a spinner with live status
  while the model streams or runs tools, plus an approval card when a gated
  tool awaits your decision.
- **Live RAM readout:** the bottom-right status strip shows the app's physical
  memory footprint, refreshed every 3 s.
- **Agent loop:** native OpenAI `tool_calls` streaming with `list_dir`,
  `read_file`, `write_file`, and `run_shell`. The pane shield menu selects the
  execution policy: **Automatic**, **Ask every time**, or **Model check**. Model
  check asks the selected LM Studio model to review each proposed call and
  falls back to user approval on a denial or unreadable response. A separate
  toggle shows or hides tool activity without changing stored history or model
  context. File tools stay inside the workspace; shell tools retain their
  timeout and output bounds.
- **Providers:** LM Studio models (local and LM Link remote, both served by the
  LM Studio API) plus a cloud provider on the Gemini free tier. Grouped model
  menu with source labels, per-session reasoning level, Settings sheet for the
  server base URL.
- **Local model server:** toolbar server button (or ⇧⌘L) opens a control panel
  backed by the installed `lms` CLI. Start and stop the local LM Studio server,
  inspect loaded models, load a downloaded local LLM, and unload local models.
  Models are labelled **This Mac**, **LM Link · device**, **Remote endpoint ·
  workspace**, or neutral **LM Studio** when identity is unresolved. LM Link and
  configured remote-endpoint models are visible but read-only here.
- **Deep Research:** primary-agent research planner with a user-defined 1–8
  workers, workspace and web source retrieval, editable plan approval, live
  activity, durable checkpoints/resume, a source ledger, citation audit, cited
  Markdown reports, and report follow-ups. A discovery module finds local,
  LM Link, configured REST, and private-LAN LM Studio models, scores them per
  role, and auto-assigns Lead, Workers, and Verifier. Paid model access is off
  until explicitly enabled, requires a per-project approximate paid-token
  limit, and optional managed Gemini/OpenAI Deep Research adapters also require
  `BIONIC_METAL_ENABLE_MANAGED_RESEARCH=1`.
- **Remote workspaces:** switcher for LM Link devices, custom remote LM Studio
  endpoints (probed for reachability and model count), and remote Bionic
  machines over SSH (`user@host:path`). SSH workspaces get a file
  browser/editor with save, a remote command runner, and agent tools that
  execute on the remote machine under the same approval gates. Sessions are
  stored per workspace.
- **Chat core:** SSE streaming from both providers, stop/regenerate, and
  markdown rendering (headings, bullets, fenced code, quotes).
- **Router-owned Gemini:** chat, research, and managed-research Gemini calls run
  through the `model-router` skill (`stream`, `call`, `http`), so quota
  reservations, the paid gate, idempotency, cost accounting, and the shared
  ledger apply to the app. Swift never handles the Gemini key. The bridge lives
  in the linked **BionicMetalDispatcherCore** Swift package at
  `../bionicmetal-dispatcher-core`.
- **Router Dashboard (⇧⌘D):** cross-workspace quota, tasks, blacklist, cost, and
  durable request-queue status/results with cancel/retry controls. The
  **Dispatcher controls routing** switch overrides model choice in chat and
  Deep Research, with a persisted policy picker (`balanced`, `fastest`,
  `cheapest`, `best_quality`, `private`, `high_stakes`). The dispatcher's
  capability manifest is injected into chat and research context so the model
  knows the available policies, model capabilities, limits, and queue state.
  Task text is hidden by default.
- **Router-driven research:** Create Plan asks `dispatch --json` for a
  quota-aware primary/fallback chain before falling back to local scoring.
- **Paid approval flow:** paid research requires an independent two-model poll
  recorded through the router before the run starts.
- **Sessions:** workspace-local persistence in `.bionic-metal/` (session index
  plus per-session JSON) with the workspace label in the top bar.
- **Polish:** app icon and crash logs at `~/Library/Logs/BionicMetal/`.

## Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| `⌘T` | New window/tab |
| `⇧⌘M` | Markdown viewer |
| `⇧⌘K` | Skills manager |
| `⇧⌘L` | Local model server |
| `⇧⌘R` | Deep Research |
| `⇧⌘D` | Router Dashboard |
| `⇧⌘/` | Keyboard shortcuts |
| `⌘↩` | Send message |

## Configuration

- `BIONIC_METAL_WORKSPACE=/path` — workspace root for the agent sandbox and
  session storage (defaults to the launch directory).
- `BIONIC_METAL_BASE_URL` — LM Studio OpenAI-compatible base URL (default
  `http://127.0.0.1:1234/v1`; also editable in Settings).
- `BIONIC_METAL_EXCLUDE_DEVICES=name1,name2` — hides matching LM Link devices
  from the workspace switcher (substring match, comma separated).
- `MODEL_ROUTER_SCRIPT` — explicit path to `router.py` (default:
  `~/.lmstudio/skills/model-router/router.py`, then project skill roots).
- `MODEL_ROUTER_PYTHON` — Python interpreter for the router (default `python3`).
- `GEMINI_API_KEY` — not read by BionicMetal. The router owns the key
  (`GEMINI_API_KEY` or its `config.json`); set it in the router environment if
  the skill config is absent.
- `BIONIC_METAL_DISABLE_LAN_SCAN=1` — disables private-LAN model discovery.
- `BIONIC_METAL_ENABLE_MANAGED_RESEARCH=1` — enables the optional paid managed
  Deep Research adapters after the in-app paid-model toggle is also enabled.
- `OPENAI_API_KEY` and optional `BIONIC_METAL_OPENAI_RESEARCH_MODEL` — enable
  and configure the managed OpenAI research adapter.
- `default.metallib` beside a standalone binary — preferred precompiled
  shaders; otherwise the embedded shader source is compiled at launch.

## Privacy

- Session and workspace data stays under `.bionic-metal/` in the chosen
  workspace.
- API keys stay in the environment or local configuration and are never
  committed to the repository.
- Remote workspaces connect only to hosts you configure, using key-based SSH
  (`BatchMode`, no password prompts).

## Versioning & releases

- `VERSION` holds the current SemVer; `scripts/make_app.sh` stamps it into the
  app's `Info.plist` (`CFBundleShortVersionString` and build number).
- The app is pre-1.0: features bump the minor number (0.22 → 0.23) and fixes
  bump the patch number (0.22.0 → 0.22.1). Reaching 1.0 is a deliberate
  decision once the feature set is complete.
- [GUIDE.md](GUIDE.md) is versioned with the app. Each revision updates its
  header, affected instructions, and revision-history table.

## Known limitations

- HTTP-only remote workspaces are chat-only; add them as SSH workspaces to
  browse/edit files and run agent tools remotely. SSH requires Remote Login on
  the other Mac and key-based auth.
- Token budgeting is only as accurate as the loaded model's tokenizer; models
  without a local `tokenizer.json` fall back to a heuristic estimate, and the
  renderer keeps an 800k-character safety cap.
- Tabs are native window tabs; there is no per-pane session tab strip, and the
  markdown viewer only renders Markdown (no PDF or image previews).
- The local model-server panel controls the LM Studio installation on this
  Mac only. LM Link and custom remote endpoint models are identified but must be
  managed on their own device or server.
- Notarization and signing are ad-hoc placeholders.
