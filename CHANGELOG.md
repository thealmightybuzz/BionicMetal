# Changelog

All notable changes to BionicMetal are documented here.
Format: [Keep a Changelog](https://keepachangelog.com/) · Versioning: SemVer.

## v0.24.0 — 2026-12-14
### Added
- Per-pane tool execution control: Automatic, Ask every time, or Model check.
  Model check reviews each proposed call with the selected LM Studio model and
  falls back to user approval when the review denies or cannot be parsed.
- Show/hide tool calls toggle. Hidden tool activity remains in session history
  and model context.
- Deep Research workspace with a primary research agent, bounded parallel
  workers, editable plan approval, workspace/web retrieval, source ledger,
  citation audit, durable checkpoints/resume, activity timeline, cited reports,
  and follow-up questions.
- Automatic research-model discovery across local LM Studio, LM Link,
  configured REST endpoints, and private-LAN LM Studio servers.
- Ability-based Auto assignment for Lead, Workers, and Verifier, with
  user-changeable selectors for every role.
- User-defined research worker count from 1–8.
- Explicit paid-model enablement and a per-project approximate paid-token cap.
- Optional managed Gemini and OpenAI Deep Research adapters behind both the
  in-app paid toggle and an environment opt-in.
- A 24-case research benchmark dataset and structural quality evaluator.
### Changed
- Gemini chat and research now run through the `model-router` skill via a new
  `RouterClient`: quota reservations, the paid gate, idempotency, cost
  accounting, and the shared cross-workspace ledger apply to the app. Swift no
  longer handles the Gemini key on those paths.
- Gemini model discovery comes from `router.py list --json`; the hard-coded
  free/paid lists and the JSON config-key read were removed from the chat path.
- LM Studio streams request a final usage chunk and log real input/output tokens
  to the router ledger instead of relying only on local estimates.
- Gemini tool-result turns are preserved as text instead of being silently
  dropped from the request body.
- Model execution defaults to Ask every time when no prior preference exists.
- Tool approval cards show the model-check denial or failure reason.
- Research tasks use explicit reasoning-depth and research-depth controls;
  provider-native hidden reasoning is never fabricated or exposed.
### Security
- SSH write containment now canonicalizes and re-validates every step (nearest
  existing ancestor, post-mkdir parent, and the leaf), so an intermediate
  symlink inside the workspace can no longer direct a write outside the root.
  Only newly created files are forced to mode 0600; overwrites preserve modes.
- SSH reads respect the requested cap: output capture is bounded by the read
  limit (capped at 16 MiB) and oversized files raise an explicit error instead of
  being silently truncated. A 1.5 MB file now returns in full.
- `run_shell` no longer hangs past its timeout when a background grandchild holds
  the output pipe: descendants are reaped and the read end is force-closed on
  both normal exit and timeout.
- Per-project paid-token limits are hard caps. Paid calls reserve input plus a
  conservative output allowance atomically before execution (and send that as the
  provider max-output limit), worker batches are reserved up front, and managed
  Deep Research enforces the cap live while polling.
- Discovered LAN/REST model endpoints require explicit user trust before they can
  be auto-assigned or receive workspace content; untrusted endpoints stay visible
  but unusable.
- Research web fetches block loopback, private, link-local, carrier-grade-NAT,
  and cloud-metadata addresses (IPv4 + IPv6) and cap redirects at five hops with
  per-hop re-validation.
- Session, research, and crash files are created with mode 0600 from the start.
### Fixed
- `removeWorkspace` accepts both `remote-` and `ssh-` workspace ids so every saved
  custom workspace can be removed.
- Release builds use `-O` instead of `-Ounchecked`, keeping bounds/overflow checks
  on in optimized binaries.
- Verification and synthesis prompts repeat the untrusted-content boundary so
  embedded directives in findings or sources cannot alter tool policy.
- Tool approval is default-deny: Deny stays on Esc and Approve has no keyboard
  shortcut, so a stray Return while typing can never approve a call.

## v0.23.1 — 2026-12-14
### Fixed
- Port numbers and technical counts no longer use locale grouping separators;
  the local server now displays `1234`, not `1,234`.
- Chat pane controls are docked above and below the transcript instead of
  overlaying it, so toolbars cannot cover messages in regular or split views.
### Changed
- Model Server, Skills, Markdown Viewer, Remote Workspace, and Settings use a
  shared title treatment and aligned header spacing.
- Icon-only toolbar actions have consistent hit targets and accessibility labels.
- Model Server errors now offer inline Copy and Retry actions.
- The server status card stays visible while the model list scrolls, and the
  sheet shows a loading state instead of a transient empty inventory.
- Long model names and status text compress cleanly in narrow panes.
- The top bar groups Markdown, Skills, remote files, and shortcut help under a
  single Tools menu.
- Split panes now have a visible draggable divider, double-click equalization,
  and a cyan focus border on the active pane.
- Chat status uses explicit Ready, Connecting, Thinking, Tool, Approval, Error,
  and Offline badges.
- Native window chrome uses an elevated dark surface while the Metal transcript
  canvas stays pure black.
- Added a Keyboard Shortcuts reference sheet.

## v0.23.0 — 2026-12-14
### Added
- Local Model Server panel (toolbar server button or ⇧⌘L), backed by the
  installed `lms` CLI: start/stop the server, inspect loaded models, load a
  downloaded local LLM, and unload local models.
- Model source labels distinguish **This Mac**, **LM Link · device**, **Remote
  endpoint · workspace**, and unresolved LM Studio models in the server panel and
  chat model picker.
- Loaded and downloaded model lists show source, status, context length, and
  size; LM Link and remote endpoint models remain read-only.
- Added a draft 0.23 instruction guide covering installation, local model-server
  control, source labels, workspaces, tools, skills, privacy, and troubleshooting.

## v0.22.3 — 2026-12-14
### Fixed
- The skills page only listed `~/.lmstudio/skills`. It now also shows the skills
  bundled with LM Studio Bionic and project skills from the workspace folder
  (`skills/` or `.agents/skills`).
- Project skill lookup no longer depends on the process working directory, which
  is `/` when the app is launched from Finder.
### Changed
- The skills list re-scans when the page opens, so skills installed elsewhere
  appear without restarting.

## v0.22.2 — 2026-12-14
### Added
- `scripts/make_dmg.sh` builds a drag-to-Applications disk image from the
  packaged app bundle.
### Fixed
- Switching back to This Mac (or any workspace whose newest session is open in
  another window or pane) could leave the window empty. A window now opens the
  newest session it can own, or starts a fresh one, so the workspace always has
  content after switching.
- A session file that is missing or unreadable now starts a new session instead
  of presenting an empty workspace.
- Tokens from a run that was stopped, or left behind by a workspace switch, can
  no longer appear in the conversation you switched to.
- A wrongly typed saved-workspace preference no longer hides your remote
  workspaces.

## v0.22.1 — 2026-12-14
### Changed
- Streaming renders plain text and applies Markdown once a message completes,
  so formatting cost no longer grows quadratically during a long reply.
- Token estimates are cached per message and refreshed at most twice a second
  for the message being streamed.
- The transcript bitmap and texture are reused when their size is unchanged.
- Tool and shell output is read in bounded chunks (64 KB per call).
### Fixed
- Transcript content was drawn above its intended position; short transcripts
  now sit centred and tall ones start at the top margin.
- The newest lines of a long transcript could be unreachable: the render window
  is now bounded so every kept message fits the text texture.
- Switching between sessions with the same message count could keep the previous
  session's earlier messages on screen.
- Two windows could open and overwrite the same session; a session now belongs
  to one window, and a delayed save keeps its original workspace, session and
  reasoning level.
- A model-list refresh started in a previous workspace could replace the current
  one, and a stopped run could still deliver a finished tool result.
- SSH workspaces: the default `~` root now expands, symlinked paths can no
  longer read, list or write outside the workspace, and writes are atomic and
  leave the target untouched if encoding fails.
- Provider errors (non-200 responses, error payloads, blocked requests) are
  reported instead of ending in an empty reply marked as connected.

## v0.22.0 — 2026-12-14
### Changed
- Project version numbering restarted at 0.22.0 while the app is pre-1.0.
  Feature work bumps the minor number, fixes bump the patch number (e.g.
  0.22.1, 0.23.0). Earlier v2.x entries keep their original numbers.

## v2.1.1 — 2026-12-14
### Changed
- README rewritten as setup and usage documentation: requirements, build
  steps, features, shortcuts, configuration, privacy and limitations.
- Removed internal engineering notes and screenshots from the repository.
- Cleaned code comments so they describe behavior rather than project history.
### Fixed
- `.gitignore` binary pattern is now anchored, so `Sources/BionicMetal` is
  included in the published repository.

## v2.1.0 — 2026-12-14
### Added
- Skills manager page (wand icon / ⇧⌘K): lists installed global and project skills,
  toggles agent auto-invocation and user-invocation by editing `SKILL.md` front
  matter, and edits skill JSON settings (e.g. model-router config/registry) with
  validation.
- Import existing LM Studio Bionic projects into the workspace picker
  (folder chip menu), plus “Reveal in Finder” and manual folder chooser.
### Fixed
- Workspace folder resolution for Finder launches (cwd `/` no longer breaks
  session storage); persisted folder, `~/Documents` auto-detection and fallback.
- Preferences migration across the MetalBionic → BionicMetal bundle-ID rename
  (server URL, workspaces, active workspace, split layout).
- LM Link device list cached so remote workspaces stay visible during discovery
  hiccups.
### Changed
- Device exclusions are configured via `BIONIC_METAL_EXCLUDE_DEVICES` (no names
  hardcoded); `lms` path resolved from `LMS_BIN`, home directory, or PATH.

## v2.0.0 — 2026-12-14
### Added
- SSH remote Bionic workspaces: file browser/editor with save, remote command
  runner, and agent tools executing on the remote machine through a pluggable
  workspace backend (local sandbox or SSH).
- Native window tabbing (⌘T) with per-window session isolation.
### Security
- BatchMode SSH with connection multiplexing, symlink-resolved containment and
  `..` rejection; session files written 0600.

## v1.9.0 — 2026-12-14
### Added
- Live RAM footprint badge (bottom-right), reporting `phys_footprint`.

## v1.8.0 — 2026-12-14
### Added
- Build-time Metal compilation: `Shaders.metal` → `default.metallib` bundled in
  the app, preferred by the pipeline loader (runtime-source fallback).
- `MTLBinaryArchive` pipeline cache for faster launches.

## v1.7.0 — 2026-12-14
### Added
- Manual metallib build script and metallib-first loading path.

## v1.6.0 — 2026-12-14
### Changed
- Apple Silicon optimization pass: arm64-only `-Ounchecked` release,
  dead-strip + `strip -x`, unified-memory shared textures, one shader pipeline
  shared by all panes/windows.

## v1.5.0 — 2026-12-14
### Added
- Side-by-side chat panes (independent sessions) and a built-in Markdown viewer
  for workspace files (⇧⌘M).

## v1.4.0 — 2026-12-14
### Added
- Real byte-level BPE tokenizer for the transcript token budget, loaded from the
  model's `tokenizer.json` (heuristic fallback).
- Window tabbing support.

## v1.3.0 — 2026-12-14
### Changed
- Incremental transcript assembly, ~100k-token window with whole-message
  trimming, idle rendering paused (0% CPU), shell timeout kills the descendant
  process tree.

## v1.2.0 — 2026-12-14
### Added
- Remote workspaces: LM Link device switcher, custom LM Studio HTTP endpoints
  with probing, per-workspace sessions.
### Security
- Session files/directories written 0600/0700; URL/id validation; stream-safe
  workspace switching.

## v1.1.0 — 2026-12-14
### Added
- Thinking indicator (pulsing dots + spinner); solid black background with
  high-contrast palette.

## v1.0.0 — 2026-12-13
### Added
- Metal-first transcript renderer (SwiftUI + MTKView, 120 fps while streaming),
  CoreText texture atlas, SSE chat against LM Studio, native tool-calling agent
  loop with approval gates, per-workspace session persistence, and a packaged
  `.app`.
