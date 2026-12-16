# First run without LM Studio: LAN model discovery (design)

Date: 2026-12-16 · Status: proposed — awaiting approval

## Intent

cowcat.ai must open and be usable on a Mac where LM Studio was never installed.
Models come from wherever they already run: OpenAI-compatible servers on the
LAN, and LM Link peers when the user has installed `llmster`. The first-run
blocking "LM Studio was not found" modal goes away. Discovery lives in
Settings → Workspaces (approved approach: silent degradation, no new
first-run sheet), with one small affordance in the workspace menu so the
feature can actually be found.

## Why

`checkSetup()` ([ContentView.swift](../../../Sources/CowcatAI/ContentView.swift))
blocks every launch when `lms` is absent. But the chat path does not need it:
`refreshModels()` skips `lms` inventory for HTTP workspaces and lists models
from `/v1/models`, and workspaces are plain persisted preferences. The only
thing missing is a way to find and select an endpoint.

## Goals

- App opens with no LM Studio/llmster; chat works against any reachable
  OpenAI-compatible endpoint.
- Discover LAN endpoints on well-known ports using the industry-standard
  `GET /v1/models` probe; list models per endpoint.
- Surface LM Link peers **only** when `lms`/llmster is installed — detected,
  never bundled — with the install requirement stated in plain text.
- Selecting a discovered endpoint creates and activates a trusted remote
  workspace in one action; manual URL entry stays available.
- Research discovery reuses the same engine instead of a port-1234 copy.

## Non-goals

- No mDNS/Bonjour (not uniformly supported across servers).
- No silent use of discovered endpoints — selection is explicit.
- No bundling or redistribution of LM Studio/llmster; no new dependencies.
- No changes to model-server or LM Link management flows themselves.

## Behavior

1. **Startup.** `checkSetup()` keeps only the bundle-integrity check (router
   present). A missing `lms` no longer produces a modal. If no model source is
   reachable, the status strip says so in source-neutral wording ("no model
   server reachable — find one in Settings → Workspaces"), and the workspace
   menu gains **Find models on the network…**, which opens Settings at the
   discovery section.
2. **Discovery engine.** `ResearchLANScanner` is promoted to a shared
   `ModelEndpointDiscovery`:
   - probes `127.0.0.1` first, then private-IPv4 subnets (existing netmask
     enumeration, /24 cap);
   - ports: 1234 (LM Studio), 11434 (Ollama), 8080 (llama.cpp, LocalAI),
     8000 (vLLM), 5000 (text-generation-webui), 5001 (KoboldCpp),
     1337 (Jan);
   - validity = HTTP 200 from `GET /v1/models` with at least one model id;
   - server kind is inferred from port and response headers for display only;
   - duplicates are collapsed by normalized base URL;
   - honours `COWCAT_AI_DISABLE_LAN_SCAN` (legacy name too).
3. **Settings → Workspaces → Find models.** Scan button (on demand — launch
   never scans), results list (endpoint, server kind, model count),
   **Use** → creates or activates a `remoteHTTP` workspace, and **Add URL**
   for manual entry using the existing `chatBase` validation and
   `EndpointScheme` resolution.
4. **LM Link.** When `lms` is found (`LMSExecutable.locate()`, incl.
   llmster), peers come from `lms link status --json` (existing parser).
   When it is not, the section shows: "LM Link requires llmster —
   `curl -fsSL https://lmstudio.ai/install.sh | bash`, then `lms login` and
   `lms link enable`." Nothing is downloaded or executed.
5. **Trust.** Clicking **Use** is the explicit trust signal: the workspace is
   created and research-endpoint trust is granted for that base URL.
   Discovered-but-unselected endpoints remain untrusted.
6. **Research.** `ResearchModelDiscovery` consumes the shared engine with
   identical results otherwise.

## Decisions taken (mine, correctable)

- On-demand scan, not automatic at launch: startup stays fast; the hint in
  step 1 points at it.
- Standard port list above; `/v1/models` alone decides validity, so an
  endpoint on a non-standard port still works when added manually.
- `Use` writes a workspace; it never mutates `AppSettings.serverURLString`
  (the local LM Studio setting) — remote endpoints stay workspaces.
- One self-test flag, `--discovery-test`, covering the pure logic; live
  probes stay allowlisted/local.

## Constraints

- Standard library/SDK only; no new SwiftPM targets or external binaries.
- Outbound probes to localhost and RFC1918 addresses only; no listeners.
- llmster absence is a normal state, never an error dialog.

## Tests

- Unit-level (selftest): port list, URL normalization, duplicate collapse,
  kind labeling, LM Link availability gating, workspace creation + trust from
  a discovered endpoint.
- `--discovery-test` registered in `CowcatAIApp.swift`, wired into CI (the
  release gate fails otherwise).
- Manual: scan with only Ollama running; verify Use → chat; verify no-lms
  launch shows no modal and the status hint.

## Documentation

- README requirements: "LM Studio **or** any OpenAI-compatible server (Ollama,
  llama.cpp, vLLM, …)"; LM Link requires llmster.
- GUIDE: new "Finding models on the network" subsection under Workspaces;
  install section unchanged.
- ROADMAP: remove the implicit LM Studio prerequisite; note discovery.

## Open questions

None.
