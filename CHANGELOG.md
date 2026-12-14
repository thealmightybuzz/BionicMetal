# Changelog

All notable changes to BionicMetal are documented here.
Format: [Keep a Changelog](https://keepachangelog.com/) · Versioning: SemVer.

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
