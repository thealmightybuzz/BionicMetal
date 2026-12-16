# Delegation protocol (Dispatch mode)

How a cowcat.ai agent works locally, hands work to the dispatcher, and keeps
going while that work runs. Available to a model only when the pane is in
**Dispatch** mode; in Single mode none of these tools exist.

## 1. Local processes

- `run_shell` runs a command **inside the conversation's workspace** (the
  folder shown in the app bar). The working directory is the workspace, paths
  are sandbox-checked (symlinks resolved, escapes rejected), and output is
  captured.
- Default wall clock is **30 s** (`COWCAT_AI_SHELL_TIMEOUT` raises it; the legacy
  `BIONIC_METAL_SHELL_TIMEOUT` / `METAL_BIONIC_SHELL_TIMEOUT` still work). On
  timeout the whole process group is killed, so nothing keeps running behind
  the agent's back.
- Long-running work therefore belongs in the dispatcher, not in `run_shell`.
  Short local steps (a test, a git status) stay local because they are faster
  than a round trip.

## 2. Non-blocking delegation

`dispatcher_interact` only **submits**; it returns a job id immediately:

```
submit  ->  {id: "q1a2b3", state: "queued"}
```

While it runs the agent keeps working: more `run_shell` calls, file edits, or
additional submits (they run in parallel). Results are fetched when useful:

```
dispatcher_result {id, max_chars?: 800, timeout_seconds?: 0}
```

`timeout_seconds: 0` (the default) is a **non-blocking poll**: it returns the
current state at once. Use a positive timeout only when the agent has nothing
else to do and would otherwise spin.

## 3. Control dialogue (v2)

Every exchange uses the same compact shape, short keys, no prose:

| Step | Call | Reply |
| --- | --- | --- |
| submit | `{task, prompt?, model?, complexity?, needs?}` | `{id, state}` |
| **batch submit** | `{tasks: [..8 prompts]}` | one `id:state` line per subtask |
| poll | `{id, max_chars?}` | `{id, state, result?: {reply, reply_chars, truncated}, error?}` |
| **batch poll** | `{ids: [..16], include_done?: false}` | `id:state[:text]` lines; finished jobs omitted by default |
| list | `{limit?, detail?: false}` | `id:state model` lines |
| wait | `{id, timeout_seconds}` | same as poll, blocks at most the timeout |
| cancel | `{id}` | `{id, state}` |

Prompts are hard-capped at 6,000 characters (marker added when cut). Poll
payloads omit job event logs unless explicitly requested.

States: `queued -> running -> succeeded | failed`. `failed` carries `error`;
`succeeded` carries `result.reply` (truncated to `max_chars`, 800 by default,
with `reply_chars` and `truncated` telling the agent whether to ask for more).

## 4. Token budget rules

- Task lines are short: one imperative sentence, target < 40 tokens.
- Never restate the conversation in a subtask; pass only what the sub-model
  cannot infer, and prefer a file path over pasted content.
- One poll costs tens of tokens, so poll **after** doing local work, not in a
  loop.
- Keep the default 800-character result cap unless the full text is needed;
  request the remainder once, deliberately.
- `dispatcher_jobs` defaults to compact `id:state` lines; use `detail: true`
  only for debugging.
- Submit parallel subtasks first, then poll all ids once, instead of waiting on
  each in turn.

## 5. Failure handling

- `failed` + `error` is terminal for that job; resubmit with a sharper task if
  it is worth retrying, otherwise report it.
- Transport failures on the local endpoint trigger the app's server auto-start
  and a single retry before the call is reported as failed.
- The dispatcher never routes work back to the conversation model, so a
  subtask cannot deadlock on its own parent.

## 6. Why this shape

The agent loop is sequential per tool call but the dispatcher is asynchronous:
submitting first and polling later lets one conversation keep several models
busy, keeps every payload bounded, and makes a stalled provider a `failed`
state rather than a hung session.

## 7. Optimization record

The protocol was reviewed by three models in two passes, as the project's
dispatcher is itself the tool being optimized:

| Pass | Model | Verdict / notable advice | Adopted |
| --- | --- | --- | --- |
| 1 | gemini-3.1-flash-lite | drop event logs from polls, batch the poll, avoid re-sending finished states | yes (batch poll, events opt-in) |
| 1 | Qwen3-14B-MLX | batch submit, pre-truncate long prompts, let the dispatcher choose the model | yes (tasks[], 6k prompt cap) |
| 2 | Qwen4-35B-A3B-abliterated (a policy-excluded device) | "ship v2 now"; default batch polls to non-terminal ids; collapse state vocabulary | yes (finished jobs omitted unless asked) |

Rejected, with reasons: binary/Protobuf transport (breaks debuggability, saves
little on short JSON), websocket push and callbacks (new moving parts for a
LAN tool), removing `wait` (it keeps idle agents from spinning), removing the
explicit `model` option (needed for pinning), session-handle rework (the app
already supplies workspace identity).

Measured effect of v2 on a typical 3-subtask delegation: one submit call and
one poll call instead of six round trips, and poll payloads are bounded at 400
characters per unfinished job.
