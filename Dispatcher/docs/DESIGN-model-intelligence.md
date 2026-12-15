# Design — dispatcher model intelligence and LAN coordination

Status: proposed. Supersedes the manual-telemetry era of v0.3.x.
Principle: **no model ever selects another model.** Selection is deterministic,
explainable, and auditable. A language model may describe a task; it may not
rank candidates.

## 1. Why

The dispatcher routes work but has only ever learned from humans: `feedback` is
typed by an agent or a person, so success and latency that the queue already
observes are thrown away. Model capability metadata is hand-written and only
as complete as the last person who edited `registry.json`. Discovery is
Gemini-only and caches to a side file without reconciling the registry. Nothing
knows what another BionicMetal instance on the LAN has loaded or is running.

## 2. Capability and limitation model

Each model carries one record, built from four sources, in increasing trust:

| Source | Provides | Trust |
|---|---|---|
| Static registry | family, tier, price, context, modalities, tools, strengths, class | declarative |
| Provider discovery | existence, id, context window, modality flags, retirement | authoritative for existence |
| Local probes | reachability, load time, max concurrency, tokens/sec | authoritative for availability |
| Observed outcomes | success, quality, latency, empty/truncated rate per task class | authoritative for fitness |

Fields the selector consumes:

- **envelope** — context in, max out, modalities, tool calling, JSON mode, streaming, reasoning tokens.
- **limits** — max concurrency, rate limits, known failure modes (e.g. `truncates_long_output`, `weak_arithmetic`, `no_tool_calling`), retirement date.
- **economics** — tier (free/paid), in/out price per Mtok, notional cost.
- **fitness** — per task class: n, success rate, mean quality, p50/p95 latency, empty rate, truncation rate, retries — exponentially decayed (half-life 7 days).

Limitations are first-class data, not prose: a model known to truncate gets a
truncation penalty before it gets a chance to fail, and the LM Studio adapter's
empty/truncated detection supplies that evidence automatically.

## 3. Discovery and reconciliation

`refresh --provider gemini|lmstudio|link|openai-compat|all` runs idempotent
drivers:

- **gemini** — `GET /v1beta/models` with the API key from env/Keychain/config; context and modality flags come from the response.
- **lmstudio** — `GET {base}/v1/models` on the running server; `cloud:` ids are kept distinguishable from on-device ids.
- **link** — peer device inventories via the `lm-link` CLI (the same source the app uses), including models loaded only on another Mac.
- **openai-compat** — any configured `{base_url, key_ref, models_path}` (OpenRouter, Groq, Together, vLLM, Ollama).

Reconciliation rules: new models are added with `discovered: true` and an
assumed `capability_class` from provider metadata; models absent for two
consecutive refreshes are marked `retired` (not deleted — their fitness history
is evidence); blacklists, prices and hand-written notes always win; API keys
never enter `registry.json` (they live in env, Keychain, or `config.json`).

## 4. Selection

Deterministic, two stages, always explainable:

1. **Hard filters** — capability floor for the task class, required modalities,
   context fit for the prompt, privacy/`private_only`, retirement, open circuit,
   quota headroom, and concurrency saturation.
2. **Score** — weighted sum over expected quality (observed, shrunk to priors),
   success probability, latency (p50 for interactive work), cost, queue load,
   privacy, plus a UCB-style exploration bonus for under-sampled
   (model, task_class) pairs so a new model is not starved by a familiar one.

Every candidate carries its score breakdown and rationale, so "why this model"
is answerable from the dispatch response alone — no second model, no guessing.

## 5. Automatic telemetry

The queue worker is the sensor. On every terminal transition it records
success/failure, wall-clock latency, tokens, cost, and whether the completion
was empty or truncated, keyed by (model, task class). Manual `feedback` remains
and is weighted above automatic signal.

## 6. LAN coordination between BionicMetal instances

Goal: use the whole desk, not one machine — and never double-spend an API key.

- **Transport** — `dispatcher serve` exposes a small JSON HTTP API on a fixed
  port, advertised over Bonjour (`_bionicmetal-dispatch._tcp`), with the LM Link
  device list as a bootstrap seed. No filesystem sharing: file sync cannot be
  locked safely across machines.
- **Endpoints** — `/v1/peer/hello`, `/inventory` (models + envelope),
  `/fitness` (decayed stats), `/capacity` (queued/running vs max concurrency),
  `/job` (offload), `/job/{id}` (status), `/lease/{id}` (heartbeat).
- **Ownership** — exactly one owner per job: the instance that accepted it.
  Peers offer capacity, never a shared mutable queue. A job may be offloaded
  when the model exists only on a peer (a model loaded on another Mac cannot run
  locally), or when the owner is saturated and the peer is idle.
- **Failure** — leases are heartbeated; an expired lease marks the job `unknown`
  rather than rerunning it, because a silently repeated paid call is worse than
  a reported gap.
- **Shared quota** — the usage ledger is per-machine today, so two instances
  sharing one API key can double-spend it. Elect a ledger leader by lowest
  instance id; peers ask the leader to reserve quota before paid calls.

## 7. Phasing

1. **Fitness**: decayed store, automatic recording from the queue, selection
   terms, load awareness, capability output. *(in progress)*
2. **Discovery**: multi-provider drivers + registry reconciliation.
3. **LAN**: peer API, inventory/fitness gossip, offload, ledger leadership.

Each phase ships with regression tests that fail on the old behaviour.
