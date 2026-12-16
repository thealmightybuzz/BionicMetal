# cowcat.ai — User Guide

| | |
| --- | --- |
| App version | 0.45.1 (dispatcher 0.6.3) |
| Guide revision | 13 |
| Updated | 2026-12-16 |

## Welcome

cowcat.ai is free software under the GNU General Public License v2.0
(see LICENSE). Third-party components are listed in docs/THIRD-PARTY.md.

cowcat.ai is a lightweight AI workspace for your Mac. It connects to the
models you already have in LM Studio and adds chat, agent tools, deep research,
and smart model routing on top. This guide explains how to use it.

> **Please read first:** cowcat.ai is built mostly by AI agents under human
> direction and may contain mistakes. Watch what it does, review every approval,
> keep backups of important work, and verify its answers before acting on them.

## What you need

- A Mac with Apple silicon, running macOS 14 or later.
- [LM Studio](https://lmstudio.ai) installed, with at least one model downloaded.

## Install

1. Download cowcat.ai from the
   [releases page](https://github.com/thebigbigbuzz/cowcat.ai/releases).
2. Open the downloaded file and drag **cowcat.ai** into **Applications**.
3. Launch it from Applications.

If macOS blocks the first launch, open **System Settings → Privacy & Security**
and allow cowcat.ai to run.

## Your first conversation

1. When asked, choose a **workspace folder** — this is where your files and
   conversations live.
2. Open the **model server** panel (the server icon in the top bar).
3. If the server is stopped, start it, then load a model.
4. Pick that model from the **model menu** and start typing.

The model list refreshes automatically when you start the server or load a model.

## Chatting

- The **model menu** groups models by where they live: this Mac, a linked
  device, or a remote server. Cloud models get their own sections — Gemini's
  free tier, and LM Studio cloud models when the server offers them.
- The **Single / Dispatch** switch in the chat toolbar chooses who picks the
  model: **Single** uses the model you selected; **Dispatch** lets the
  dispatcher choose a model per message (routing policy lives in the
  dispatcher dashboard).
- The dispatcher's model list can be refreshed on request: ask the assistant
  to update its models (it uses the registry-refresh tool), or run
  `refresh --probe --update-registry` in the dispatcher folder. It adds new
  models, retires ones Google no longer serves, and asks a working free model
  to categorise the additions. Use it occasionally, not every turn.
- The **thinking-level** menu sets how much the model reasons before answering
  (Auto, Off, Low, Medium, or High).
- **Send** submits your message; **Stop** ends a reply that's still streaming;
  the **↺** button regenerates the last answer.
- A status badge shows what's happening: Ready, Connecting, Thinking, Tool,
  Approval, Error, or Offline.
- Very long conversations keep the most recent part and show an "earlier context
  trimmed" marker where older messages were dropped.

## The model server panel

Open it with the server icon in the top bar. It lets you:

- **Start** and **Stop** the LM Studio server on this Mac.
- See which models are currently **loaded**.
- **Load** a downloaded model or **unload** one.

Models are labelled by where they come from. You can load and unload models that
live on **This Mac**; models on linked devices or remote servers are shown but
must be managed on their own machine.

## Working with the agent

When you give the agent a task, it can read your files, write changes, and run
commands. Reading is allowed automatically; anything that writes or runs a
command asks for your approval first.

The **shield menu** lets you choose how careful it is:

- **Automatic** — do what's needed without asking.
- **Ask every time** — always ask before writing or running anything.
- **Model check** — have the model review each action and fall back to asking
  you if it's unsure.

Safety rules:

- The agent can only touch files inside your workspace folder.
- It cannot read or write outside the workspace, and shortcuts that would escape
  it are blocked.
- Never approve a command you don't trust.

## Deep Research

Deep Research answers a multi-step question by planning a set of searches across
your workspace and the web, running a team of worker agents, and writing a
report with citations. You review and approve the plan before it runs, and you
can set the number of workers.

## Workspaces

cowcat.ai can switch between different contexts using the workspace menu:

- **This Mac** — models on LM Studio running here, and files in your local folder.
- **Linked devices** — models on another Mac shared through LM Link. Picking a
  device scopes the model menu to that device's loaded models, so switching
  devices really changes where your chat runs. If a device has nothing loaded,
  load a model on it in LM Studio first.
- **Remote servers** — another LM Studio-compatible server on your network.
- **Another Mac over SSH** — browse and edit files, run commands, and use the
  agent on a remote Mac.

Each workspace keeps its own conversation history, so switching never mixes them
up.

## Skills

Skills add reusable abilities to the agent. Open the **Skills manager** to see
what's installed and turn skills on or off.

## Privacy & security

- Your conversations and files stay on your Mac, in your workspace folder.
- cowcat.ai uses the models already in LM Studio; it does not upload your files
  as part of normal use.
- Cloud models receive the prompts you send. Review prompts before sending
  anything sensitive, and keep backups of important work.

## Troubleshooting

- **"The server won't start"** — open the model server panel and read the error
  banner; often another program is already using the port.
- **"Offline"** — make sure the local server is running and a model is loaded,
  or check the remote server's address.
- **A model is read-only or won't load** — it's probably hosted on another
  device; load or unload it there.
- **Can't connect to another Mac** — make sure that Mac has Remote Login (SSH)
  enabled and your key is set up.
- **Cloud models don't appear** — check that your Gemini key is configured
  in Settings (the dispatcher stores it in a 0600 file outside the app).
- **Loading a large model takes a long time** — this is normal; keep the panel
  open to watch progress.

## Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| `⌘T` | New window/tab |
| `⇧⌘M` | Markdown viewer |
| `⇧⌘K` | Skills manager |
| `⇧⌘L` | Model server panel |
| `⇧⌘R` | Deep Research |
| `⇧⌘D` | Usage & routing dashboard |
| `⇧⌘/` | Keyboard shortcuts |
| `⌘↩` | Send message |
| `Esc` | Close a window or decline an approval |

## Revision history

| Guide revision | App revision | Date | Change |
| --- | --- | --- | --- |
| 1 | 0.23.0 | 2026-12-14 | Initial guide covering installation, chat, the model server, workspaces, tools, skills, Markdown, Gemini, privacy, and troubleshooting. |
| 2 | 0.23.1 | 2026-12-14 | Updated pane controls, model-server actions, split panes, status badges, and shortcuts. |
| 3 | 0.24.0 | 2026-12-14 | Added tool controls and Deep Research, and refreshed installation instructions. |
| 4 | 0.25.0 | 2026-12-14 | Added dual version display and HTTPS endpoint handling. |
| 5 | 0.26.0 | 2026-12-15 | Added dispatcher policies, capability context, and the request queue dashboard. |
| 6 | 0.27.0 | 2026-12-15 | Improved linked-device discovery and switching, model-list reliability, cloud model sections, and access to the Single / Dispatch switch. |
| 7 | 0.27.1 | 2026-12-15 | Fixed source-build automation for the separate dispatcher-core dependency. |
| 8 | 0.28.1 | 2026-12-15 | The dispatcher now ships inside the app; setup no longer needs a separate skill folder or checkout, and dispatcher state lives in Application Support. |
| 9 | 0.28.2 | 2026-12-15 | Added the on-request model-registry refresh (tool and CLI) with live probing and model-assisted classification. |
