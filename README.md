# BionicMetal

A lightweight AI workspace for your Mac.

[User guide](GUIDE.md) · [Changelog](CHANGELOG.md) · MIT License

## What is BionicMetal?

BionicMetal is an AI workspace that sits on top of [LM Studio](https://lmstudio.ai).
It uses the models you already have — running locally on your Mac, shared from
another device over LM Link, or served from a machine on your network — and adds
a chat experience, agent tools, deep research, and smart model routing. It also
works with Gemini cloud models when you connect a key.

BionicMetal is **not** a model downloader and it does not replace LM Studio. It
is a smaller, faster front end that works with the LM Studio installation you
already have.

## Please read this first

BionicMetal is built and maintained mostly by AI agents working under human
direction. Its code and behavior may contain mistakes that automated checks
missed. Don't trust it for important work without watching what it does: review
approval prompts carefully, keep backups of important work, and cross-check its
answers against other sources before acting on them.

RESTRICTED SECTION (human notes)

I mostly code 8-bit machines these days and haven't compiled a C program in 20 years. I do make some changes as I see mistakes or optimizations, but generally rely on model-cross checking and careful, modular design choices when building to avoid serious issues. Like any software, it relies on competent, vigilant users. Do not trust this software and watch what it does!

END RESTRICTED SECTION

## What you can do

- **Chat** with any LM Studio model — local, on a linked device, or on a remote
  server — with streaming replies, plus Gemini cloud models when connected.
- **Work with an agent.** Give it a task and it can look at your files, read
  them, write changes, and run commands. Anything that changes your files or
  runs a command waits for your approval.
- **Do deep research.** Ask a multi-step question and get a written report with
  citations, assembled automatically by a team of worker agents.
- **Use many models at once.** Pick a model yourself, or let BionicMetal choose
  the best one for each job and keep track of usage.
- **Switch workspaces.** Move between project folders, other Macs (over LM Link
  or SSH), and remote servers.
- **Manage skills.** Add reusable "skills" that give the agent new abilities.

## Get started

1. Install [LM Studio](https://lmstudio.ai) and download at least one model.
2. Download **BionicMetal** from the
   [releases page](https://github.com/thealmightybuzz/BionicMetal/releases) and
   drag it into your **Applications** folder.
3. Open BionicMetal, choose a workspace folder, start the local server, select a
   model, and start typing.

If macOS blocks the app on first launch, open **System Settings → Privacy &
Security** and allow BionicMetal to run.

## What you need

- A Mac with Apple silicon, running macOS 14 or later.
- [LM Studio](https://lmstudio.ai) with at least one downloaded model.

## Privacy

- Your conversations and workspace data stay on your Mac, under the workspace
  folder you choose.
- BionicMetal runs the models already in LM Studio; it does not upload your
  files as part of normal use.
- If you use a cloud model, that provider receives the prompts you send. Review
  prompts before sending anything sensitive.

## More help

- [User guide](GUIDE.md) — step-by-step instructions for everything above.
- [Changelog](CHANGELOG.md) — what's new and fixed in each version.
