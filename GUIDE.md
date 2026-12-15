# BionicMetal 0.25 — Instruction Guide

> For BionicMetal 0.25.x. This guide is updated with every application
> revision. Check the revision table at the end before relying on a workflow.

| | |
| --- | --- |
| App version | 0.25.0 (dispatcher 0.1.0) |
| Platform | macOS 14+ on Apple Silicon |
| Guide revision | 4 |
| Updated | 2026-12-14 |

**Disclaimer.** This app is built and maintained mostly by AI agents working
under human direction. Its code, documentation, and behavior may contain errors
that automated checks missed. Do not trust BionicMetal for important tasks
without constant monitoring and verification against other sources: review
tool-call approvals carefully, keep backups of important work, and cross-check
outputs before acting on them.

## 1. Overview

BionicMetal is a native macOS agent workspace with GPU-accelerated chat
rendering. It connects to LM Studio for local models, LM Link devices, and other
LM Studio-compatible servers, and can also use Gemini cloud models when a key is
configured.

The main window contains:

- A **workspace chip** for choosing the active project folder.
- A **workspace menu** for switching between This Mac, LM Link devices, remote
  endpoints, and SSH machines.
- A **model menu** with source-labelled models.
- A **Local Model Server** panel for controlling LM Studio on this Mac.
- Tabs, split panes, a Markdown viewer, and a skills manager.

## 2. Requirements

- macOS 14 or later on Apple Silicon.
- LM Studio installed on this Mac.
- The LM Studio `lms` command-line tool, normally installed with LM Studio at
  `~/.lmstudio/bin/lms`.
- At least one downloaded local LLM, or a reachable LM Link or remote endpoint.
- Command Line Tools for building from source. Full Xcode is optional.

BionicMetal finds `lms` in this order:

1. `LMS_BIN`, when set.
2. `~/.lmstudio/bin/lms`.
3. `/opt/homebrew/bin/lms`.
4. `/usr/local/bin/lms`.
5. Any `lms` on `PATH`.

## 3. Install or update

1. Download `BionicMetal-0.25.0-macOS-arm64.dmg` from the
   [v0.25.0 release](https://github.com/thealmightybuzz/BionicMetal/releases/tag/v0.25.0).
2. Open the DMG.
3. Drag **BionicMetal** to **Applications**.
4. Launch it from Applications.

The current build is ad-hoc signed rather than notarized. If macOS blocks the
first launch, open **System Settings → Privacy & Security**, find the BionicMetal
notice, and allow it to open.

To update manually later, quit BionicMetal and replace the app in Applications
with the newer release.

## 4. First launch

1. Choose a workspace folder when prompted, or use the folder chip in the top
   bar to choose one.
2. Open the **Local Model Server** panel from the server icon or press
   **⇧⌘L**.
3. Start the local server if it is stopped.
4. Load a model whose source badge says **This Mac**.
5. Choose that model from the chat model menu and send a message.

If the active endpoint is This Mac, starting the server or loading a model
refreshes the chat model list automatically.

## 5. Local Model Server panel

Open it with the server icon in the top bar or **⇧⌘L**.

### Server card

The panel reports whether the local LM Studio server is:

- **Running** — the HTTP server is accepting requests.
- **Stopped** — the HTTP server is not accepting requests.
- **Unknown** — BionicMetal could not read `lms` status yet.

**Start** and **Stop** control only the LM Studio server on this Mac. The status
card stays visible while model lists scroll. The panel shows the server port
without locale separators (`1234`, not `1,234`) and identifies the `lms` path.
Errors expose **Copy** and **Retry** actions.

A loaded model can remain in memory while the server is stopped. Server state
and model state are independent.

### Source labels

Every model is labelled by provenance:

| Label | Meaning | Local actions |
| --- | --- | --- |
| **This Mac** | Hosted by LM Studio on this Mac. | Load and unload allowed. |
| **LM Link · device** | Exposed by another Mac through LM Link. | Read-only here. |
| **Remote endpoint · workspace** | Supplied by a custom HTTP workspace configured in BionicMetal. | Read-only here; manage it on that server. |
| **LM Studio** | Source could not be proven. | Read-only. |

BionicMetal determines the source from `lms link status --json` and the
`deviceIdentifier` fields returned by `lms ls --json`. It does not infer source
from a model's name.

### Loaded models

The loaded list shows models currently resident in LM Studio, including models
loaded on LM Link devices.

- **Unload** is available only for **This Mac** entries.
- LM Link entries show **Remote · read-only** and must be unloaded on the device
  that hosts them.

### Available LLMs

This is the list returned by `lms ls --json --llm`.

- Use the filter field to search by model name, key, publisher, or source.
- **Load** is available only for **This Mac** models.
- A model already loaded on this Mac shows **Loaded**.
- Loading can take minutes and may use substantial memory. The panel remains
  responsive while the command runs.
- BionicMetal does not currently expose context-size, GPU-offload, KV-cache, or
  speculative-decoding controls. LM Studio's normal defaults are used.

### Remote endpoints

The bottom section lists custom HTTP LM Studio servers configured as workspaces.
It shows their name, URL, online state, and model count when known. BionicMetal
does not start, stop, load, or unload models on these servers from the local
panel.

## 6. Chatting

The model menu groups models by provider and includes the source label for LM
Studio models. The pane header and input controls occupy their own layout rows,
so they never cover transcript text.

- **Brain menu** selects the reasoning level: Auto, Off, Low, Medium, or High.
- **Send** submits the current message.
- **Stop** ends an in-flight response.
- **↺** regenerates the latest answer.
- A status badge shows Ready, Connecting, Thinking, Tool, Approval, Error, or
  Offline alongside the detailed status message.
- Long conversations are windowed by token budget. Whole oldest messages are
  removed and an “earlier context trimmed” marker is shown.

## 7. Workspaces

Use the workspace chip and workspace menu to switch contexts.

### This Mac

Uses the LM Studio server configured in Settings, normally
`http://127.0.0.1:1234/v1`. File and shell tools operate inside the selected
workspace folder.

### LM Link device

Uses models exposed through LM Studio's LM Link bridge. Model provenance is
still checked through `lms`; an LM Link model remains labelled with its source
device. Local file and shell tools operate in the local workspace folder.

### Remote endpoint

A custom HTTP LM Studio server, including a LAN, VPN, or tunnel address. These
workspaces are chat-only. Add one in **Settings → Workspaces** with a name and
base URL. A scheme is optional: plain hosts resolve to `https` for public
addresses and `http` for loopback, private LAN and `.local` names, and the row
previews the exact address that will be saved.

### SSH workspace

Connects to another Mac over key-based SSH using `user@host:path`. SSH
workspaces provide:

- A remote file browser and editor.
- A remote command runner.
- Agent file and shell tools that execute on the remote machine.

Remote Login must be enabled on the other Mac. BionicMetal uses non-interactive
key authentication and does not prompt for a password.

### Switching workspaces

Workspace sessions are stored separately. Switching saves the current session,
loads the target workspace's newest available session, and prevents an active
stream from writing into the wrong conversation.

## 8. Tabs and split panes

- **⌘T** — create a new window tab.
- Window ▸ Merge All Windows — combine windows into native tabs.
- The split-pane button at the top right shows two independent chat panes.
- The focused pane has a subtle cyan border. Click either pane to focus it.
- Drag the center handle to resize the panes; double-click it to restore a 50/50
  split.
- Each pane has its own session and model selection.
- Window and pane writes are serialized so concurrent views do not corrupt the
  session index.

## 9. Markdown viewer

Open from the **Tools** menu or with **⇧⌘M**.

- Scans the active workspace for `.md` and `.markdown` files.
- Renders headings, lists, quotes, and fenced code.
- Has an **Open…** action for a file outside the workspace.
- Files larger than 2 MB are skipped in the workspace scan.
- The viewer is read-only.

## 10. Skills manager

Open from the **Tools** menu or with **⇧⌘K**.

BionicMetal lists skills from:

- `~/.lmstudio/skills`.
- Skills bundled with LM Studio Bionic.
- Project skills under the workspace's `skills/` or `.agents/skills` folder.

The manager shows skill metadata and supports:

- Agent auto-invocation toggle.
- User-invocation toggle.
- Editing supported JSON configuration files with validation.

The list refreshes whenever the page opens.

## 11. Agent tools and approvals

During agent runs, BionicMetal can use:

- `list_dir` — list workspace files.
- `read_file` — read a workspace file, capped at 64 KB per call.
- `write_file` — write inside the workspace.
- `run_shell` — run a command.

`list_dir` and `read_file` are auto-approved. `write_file` and `run_shell`
display an approval card.

Safety boundaries:

- Local file tools cannot read, list, or write outside the workspace.
- Symlinks that escape the workspace are rejected.
- Approved shell commands run with your user account's access inside the
  workspace directory. Approve only commands you trust.
- SSH tools run on the remote machine under the same approval gates.
- Timed-out commands are terminated, including descendant processes.
- Command output is capped at 64 KB per call.

## 12. Gemini cloud models

Gemini chat and research calls run through the `model-router` skill. BionicMetal
launches `router.py stream` (chat) or `router.py call` (research); the router owns
the Gemini key, quota reservation, paid gate, idempotency journal, and shared
cost ledger. The app discovers Gemini models with `router.py list --json`, so the
catalog comes from the router registry rather than a hard-coded list.

Set `MODEL_ROUTER_SCRIPT` if the skill is not installed at
`~/.lmstudio/skills/model-router/router.py`. BionicMetal never reads the Gemini
key, including the managed Deep Research adapter, which uses the router’s narrow
`http` proxy.

**Router Dashboard (⇧⌘D)** shows cross-workspace quota, open tasks, the
blacklist, actual/notional cost, and the durable request queue. Task text is
hidden by default; research leases are announced privately.

The dashboard’s **Dispatcher controls routing** switch makes the dispatcher
choose models instead of the chat selector or research role pickers. Choose a
policy — balanced, fastest, cheapest, best quality, private, or high stakes. It
applies per chat turn and to all research roles, and persists across launches.
The dispatcher injects its capability manifest into the model context: policies,
task classes, model strengths/context/modalities/privacy, limits, and queue
state.

**Paid research:** with paid models enabled, the research sheet requires an
independent two-model approval poll. The poll is run with free Gemini models and
recorded via `decision` under a separate approval workspace. The router’s paid
gate still requires `billing_active: true` in `registry.json`.

## 13. Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| **⌘T** | New window tab |
| **⇧⌘M** | Markdown viewer |
| **⇧⌘K** | Skills manager |
| **⇧⌘L** | Local Model Server |
| **⇧⌘R** | Deep Research |
| **⇧⌘/** | Keyboard Shortcuts |
| **⌘↩** | Send message |
| **Esc** | Close the current sheet or deny an approval |

## 14. Data and privacy

- Session history is stored under `.bionic-metal/` in the selected workspace.
- Crash logs are written under `~/Library/Logs/BionicMetal/`.
- The local model server uses LM Studio's own models and runtime.
- LM Link and remote endpoint models remain on their source machines.
- API keys stay in their local environment or configuration files.
- BionicMetal does not upload workspace files or session history as part of
  normal operation.

The model provider you choose still receives the prompts and tool output needed
to answer a request. Review prompts before sending sensitive material.

## 15. Troubleshooting

### “lms executable not found”

Install LM Studio, confirm `~/.lmstudio/bin/lms` exists, or set `LMS_BIN` to the
absolute path and relaunch BionicMetal.

### Server will not start

Open the Local Model Server panel and read the error banner. Check that the
reported port is not already occupied. The panel starts the server using the
port LM Studio reports for its last configuration.

### Chat shows “offline”

Confirm the active workspace points to the intended LM Studio endpoint. For This
Mac, start the local server and confirm the model list appears. For a remote
endpoint, check its URL and network reachability.

### A downloaded model is labelled LM Link or is read-only

The model is hosted on another device. Use it through LM Link or manage it on
that device. BionicMetal intentionally does not load or unload peer models from
the local panel.

### An LM Link device is missing

Check that LM Link is enabled and the peer is connected. Use **Refresh devices**
or **Refresh project list** in the workspace menu. Cached devices remain visible
briefly if discovery is temporarily unavailable.

### An SSH workspace does not connect

Confirm Remote Login is enabled, the host and port are correct, and key-based
SSH works outside BionicMetal. BionicMetal does not accept password prompts.

### Gemini models do not appear

Confirm the `model-router` skill is installed at
`~/.lmstudio/skills/model-router/router.py` (or set `MODEL_ROUTER_SCRIPT`), then
reopen the model menu. `python3 router.py status --json` should report
`"gemini_key_present": true`; set `GEMINI_API_KEY` in the router environment if
it does not. BionicMetal discovers the list with `router.py list --json`.

### A model load is taking a long time

Large GGUF and MLX models can take minutes to map and load. Keep the sheet open
to see progress status. Do not start another load until the current action
finishes.

## 16. Known limitations in 0.24

- The local panel controls only LM Studio on this Mac.
- LM Link and custom remote endpoint models are read-only in the panel.
- BionicMetal cannot download models; use LM Studio for downloads.
- Advanced load configuration is not exposed.
- HTTP remote workspaces are chat-only; use SSH for remote files and tools.
- Token budgeting depends on the loaded model's tokenizer. Models without a
  local `tokenizer.json` use a heuristic estimate.
- Markdown viewing and editing are separate: the viewer is read-only.
- The app is ad-hoc signed and not notarized.
- Gemini availability and quota are controlled by the configured Google project.

## Revision history

| Guide revision | App revision | Date | Change |
| --- | --- | --- | --- |
| 1 | 0.23.0 | 2026-12-14 | Initial draft covering installation, chat, local model server, workspaces, tools, skills, Markdown, Gemini, privacy, and troubleshooting. |
| 2 | 0.23.1 | 2026-12-14 | Docked pane controls, raw technical numbers, shared sheet chrome, server loading/error actions, compact Tools menu, focused split panes, resizable divider, explicit status badges, elevated surfaces, and shortcut reference. |
| 3 | 0.24.0 | 2026-12-14 | Aligned to the 0.24.0 release; refreshed install link and documentation cleanup. |
| 4 | 0.25.0 | 2026-12-14 | Status strip always shows app and dispatcher versions; HTTPS endpoint handling (scheme defaults, save preview, transport hints). |
