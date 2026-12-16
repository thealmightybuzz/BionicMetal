# cowcat.ai

A lightweight AI workspace for Apple silicon Macs, built on top of
[LM Studio](https://lmstudio.ai).

[User guide](GUIDE.md) - [Changelog](CHANGELOG.md) - [Developing](docs/DEVELOPING.md) - [Third-party software](docs/THIRD-PARTY.md) - GPL-2.0

## What is cowcat.ai?

cowcat.ai is a fast, focused front end for the models you already run in
LM Studio: local models on your Mac, models shared from another device over
LM Link, or models served by a machine on your network. It adds a chat
experience, an agent that can read and edit files with your approval, deep
research with citations, a skills system, and model routing with usage and cost
tracking. Gemini cloud models work too when you connect your own API key.

It is not a model downloader and it does not replace LM Studio.

cowcat.ai is an independent project: it is **not affiliated with,
endorsed by, or connected to LM Studio Ltd.** "LM Studio", "Bionic" and
"LM Link" are their owner's trademarks and are used only to describe
interoperability.

## Screenshots

| | |
| --- | --- |
| **Conversation + activity**<br><img src="docs/images/main.png" width="100%" alt="Chat with the conversation on the left and dispatcher/thinking panes on the right"> | **Settings**<br><img src="docs/images/settings.png" width="100%" alt="Settings: workspace, server URL, Gemini API key, always-allowed tools, workspaces"> |
| **Local model server**<br><img src="docs/images/modelserver.png" width="100%" alt="Model server page: loaded models, load options, available models"> | **Router dashboard**<br><img src="docs/images/router.png" width="100%" alt="Router dashboard: quota, workspaces, queue, blacklist, cost"> |
| **Skills**<br><img src="docs/images/skills.png" width="100%" alt="Skills manager with per-skill settings"> | |

Screenshots come from a throwaway demo workspace; no personal data is shown.

## What you can do

- **Chat** with any LM Studio model, streaming, with a split pane that shows
  the conversation beside the model's thinking and tool output.
- **Work with an agent.** Ask for file or shell work; every change waits for
  your approval in a modal prompt.
- **Do deep research.** Multi-step questions produce written, cited reports.
- **Use many models at once.** Pick the model yourself, or let the dispatcher
  route work (free models first; paid only when you enable it).
- **Switch workspaces.** Project folders, other Macs over LM Link, remote
  machines over SSH.
- **Add skills** that teach the agent new abilities.

## Please read this first

cowcat.ai is built and maintained mostly by AI agents working under human
direction. Code and behavior may contain mistakes that automated checks missed.
Do not trust it for important work without watching what it does: review
approvals carefully, keep backups, and cross-check its answers before acting on
them.

## What you need

- A Mac with Apple silicon running macOS 14 or later.
- [LM Studio](https://lmstudio.ai) with at least one downloaded model.
- A Gemini API key if you want cloud models (optional).

The app bundles its own Python runtime for the model router; you do not need to
install Python or developer tools.

## Get started

1. Install LM Studio and download a model.
2. Download cowcat.ai from the
   [releases page](https://github.com/thebigbigbuzz/cowcat.ai/releases) and
   drag it into **Applications**.
3. Open cowcat.ai, choose a workspace folder, start the local server, pick a
   model, and type.

Releases are not notarized yet. If macOS refuses to open the app, right-click
it, choose **Open**, and confirm; or allow it under **System Settings -
Privacy & Security**.

## Privacy and safety

- Conversations, files and workspace data stay under the folder you choose.
- The Gemini API key lives in a file only your user can read (mode 0600)
  under Application Support, outside the app bundle.
- No telemetry: cowcat.ai does not phone home. With no request in flight it
  holds no network connections.
- Prompts leave your Mac only when you use a cloud model or explicitly route to
  a provider; that provider then receives them.
- Linked-device and peer features are LAN-only by design and are not exposed to
  the internet.
- Agent file and shell actions require explicit approval unless you change the
  tool policy.

## Contact

thebigbigbuzz [at] gmail [dot] com (obfuscated to keep scrapers away; translate the bracketed words).

## License and source

cowcat.ai is GPL-2.0-only. The corresponding source for every release is this
repository at the matching tag, satisfying the GPL's source-availability
obligation. Bundled third-party components and their license texts are listed in
[docs/THIRD-PARTY.md](docs/THIRD-PARTY.md) and shipped inside the app under
`Contents/Resources/legal/`.

## Known limitations

- Apple silicon only; Intel Macs and Windows are not supported.
- Not signed or notarized yet (Gatekeeper requires a right-click **Open** on
  first launch).
- Large local models need enough unified memory; memory use is shown in the
  app.
- AI-generated code: verify results and keep backups.

## More help

- [User guide](GUIDE.md) - step-by-step instructions.
- [Changelog](CHANGELOG.md) - what changed in each release.
- [Developing](docs/DEVELOPING.md) - build, test, and architecture notes.
