# BionicMetal iOS Companion — Design

**Date:** 2026-12-15
**Status:** proposed — awaiting approval
**Scope:** a native iOS companion app ("the phone") plus a small LAN "host mode"
added to the existing macOS BionicMetal app ("the Mac"). The phone is a window
into the Mac; the Mac stays the brain.

---

## 1. Intent and why

BionicMetal today is a native macOS agent workspace (Swift / SwiftUI / Metal)
that reaches models through LM Studio's local HTTP API, controls models through
the `lms` CLI, and runs Gemini + the dispatcher through a Python `router.py`
subprocess. None of those three (`lms`, Python, `router.py`) can run on iOS.

The phone app gives the same product — chat, agent tools, remote approval, Deep
Research, the router/dispatcher dashboard, skills, Markdown — on an iPhone, with one
difference: **no model loading and no local-model-management.**
The phone only ever talks to a Mac on the same LAN that is running BionicMetal.
All models, tools, research, and the Gemini key stay on the Mac; the phone
renders and (for approvals) gate-keeps.

## 1.1 Branding & naming

- The product name stays **"BionicMetal"** as an opaque brand (a proper noun),
  no longer implying the Metal graphics API.
- **"Metal" is removed from user-facing technology claims** — README/GUIDE
  feature lists, the comparison table, and marketing prose. How the transcript
  is rendered becomes an internal implementation detail, not a marketed feature
  (the phone already renders natively; the Mac's renderer is likewise treated
  as an implementation choice, not a selling point).
- **New app icon:** a **Borg tuxedo cat face** — a black-and-white tuxedo-cat
  face with a Borg cybernetic implant (metal socket + red laser replacing one
  eye, exposed circuit traces). Replaces the current gradient + `bolt.fill`
  icon produced by `IconExport.swift` / `make_app.sh`.

## 2. Goals

- Full feature parity with the Mac app **except** model loading and the
  local-model-server control panel.
- **Remote approval of agent tool calls from the phone**, gated by Face ID with
  passcode fallback (`LAPolicy.deviceOwnerAuthentication`), signed with a
  Secure-Enclave key so a lone pairing token cannot approve.
- LAN-only connectivity: mDNS discovery + manual IP:port, no WAN, no cloud relay.
- Optimized to run comfortably on any modern iPhone that supports iOS 18.
- Reuse the shared non-UI logic — Markdown, tokenizer heuristic, model/status
  types, tool-policy, session JSON — not a from-scratch rewrite. (The Metal
  renderer stays Mac-only; see §8.)

## 3. Non-goals

- No local model loading or inference on the phone.
- No `lms` / Python / `router.py` subprocess on the phone (impossible on iOS).
- No standalone operation — the phone is useless without a paired Mac.
- No file/shell tool execution on the phone's own filesystem (tools run on the
  Mac's workspace, under the Mac's existing approval gates).
- No skills editing on the phone (read-only view; editing stays Mac-side).

## 4. Anti-goals

- The phone must never become the model host or hold the Gemini key.
- Approval must never succeed without a live biometric/passcode on the phone.
- No cleartext to non-local hosts (ATS `NSAllowsLocalNetworking` only; the Mac
  bridge is TLS).

## 5. Constraints

- **Language/platform:** Swift 5.x, SwiftUI for the transcript (native `Text`/
  `AttributedString` + `TextKit2` for long content). **No custom Metal/`MTKView`
  or CoreText-texture pipeline on the phone.** iOS 18+, arm64, built for
  iPhone.
- **No subprocesses, no dynamic code:** everything the phone can't do natively
  must be delegated over the bridge to the Mac's `router.py` / `lms` / SSH.
- **ATS:** cleartext HTTP to the LAN requires `NSAppTransportSecurity →
  NSAllowsLocalNetworking = true` (does not weaken ATS for public hosts). If the
  bridge is TLS (recommended), a self-signed cert is trusted per-pairing by
  fingerprint via `URLSessionDelegate`, never a global allow.
- **Local Network privacy (iOS 14+):** `NSLocalNetworkUsageDescription` prompt +
  declared `NSBonjourServices` (`_bionicmetal._tcp.`) are required to browse the
  LAN.
- **Biometrics:** `LocalAuthentication` `.deviceOwnerAuthentication` (Face ID →
  passcode fallback); the approval signing key is a Secure Enclave NIST P-256
  key with `kSecAttrAccessControl` `.userPresence`.
- **Dispatcher portability:** the phone replaces the Mac's subprocess
  `RouterClient.swift` with a network client to the bridge's `/dispatcher`
  endpoints. The `router.py` logic itself does not move.

## 6. Approaches considered

- **A — Phone as thin remote-control companion (chosen).** New small host-mode
  server in the Mac app; phone drives the Mac's full stack. Only path that
  "retains all features." Adds a server component + wire protocol.
- **B — Phone as standalone LM Studio client.** Hits the Mac's LM Studio HTTP
  endpoint directly; zero Mac changes; but chat-only (no tools, research,
  dispatcher, Gemini). Rejected: contradicts the feature-parity goal.
- **C — Split bridge.** Lift the dispatcher core to its own LAN service; phone
  talks to it and to LM Studio independently. Rejected: splits the brain and
  loses the unified session/workspace model; only worth it if the phone must
  work with the Mac's BionicMetal UI closed (a future option, not now).

## 7. Architecture

### 7.1 Responsibility split

| Concern | Mac (host) | Phone (companion) |
| --- | --- | --- |
| Model loading / `lms` / server control | ✓ | — |
| Model inference (LM Studio / LM Link / remote) | ✓ | — |
| Chat stream aggregation & proxying | ✓ | renders deltas |
| Tool execution (list_dir/read_file/write_file/run_shell) | ✓ (in-workspace) | sends, approves |
| Deep Research orchestration + citations | ✓ | views, approves plan |
| Dispatcher / router / quota / paid gate / Gemini key | ✓ (`router.py`) | views, chooses policy |
| Tokenizer + token budgeting | ✓ (owns `tokenizer.json`) | heuristic + returned counts |
| Skills listing | ✓ (source of truth) | read-only view |
| Session persistence (`.bionic-metal/`) | ✓ | mirrors |
| Transcript rendering | ✓ (Metal) | — (native SwiftUI/TextKit2) |
| Approval gate (Face ID/passcode + signature) | verifies signature | enforces unlock |

### 7.2 Mac "host mode" bridge

A new in-process `PhoneBridge` server in the macOS app, enabled from Settings.
It wraps the app's existing `LLMClient`, `Tools`, `ManagedResearch`,
`ResearchServices`, `RouterClient`, and session store behind a LAN API.

- **Transport:** HTTPS with a per-pairing self-signed cert (fingerprint-pinned
  by the phone). SSE for chat streams; WebSocket for push events (approval
  required, research progress, dispatcher updates).
- **Discovery:** mDNS `_bionicmetal._tcp.` (`NWBrowser` / `NetServiceBrowser`);
  TXT records carry protocol version and the Mac's display name. Manual
  `host:port` entry also supported.
- **Pairing (one-time):** Mac shows a QR + short code; phone scans/enters it;
  both derive a bearer token (HKDF from the code). The phone registers its
  Secure-Enclave public key so the Mac can verify approval signatures. All
  requests then carry `Authorization: Bearer <token>`.
- **Approval integrity:** an approval payload is `{approvalId, decision, nonce,
  timestamp}` signed by the Secure-Enclave key under a live Face ID/passcode.
  The Mac verifies the signature against the registered key and checks the
  nonce/timestamp to reject replays.

### 7.3 Wire protocol (RPC surface)

| Endpoint | Purpose |
| --- | --- |
| `GET /bridge/v1/hello` | `{macName, appVersion, dispatcherVersion}` |
| `GET /bridge/v1/models` | grouped model list (local / LM Link / remote / Gemini / dispatcher catalog) |
| `POST /bridge/v1/chat` | SSE stream: deltas + `tool_calls` + status; emits `approval_required` and holds on a gated tool |
| `GET /bridge/v1/sessions` (+ `/{id}`) | mirror Mac session index / load; `POST` to save |
| `POST /bridge/v1/approvals/{id}` | consume approval (with signed attestation) |
| `GET/POST /bridge/v1/research/*` | plan creation, status, report, approvals |
| `GET /bridge/v1/dispatcher` + `/policy` | quota, queue, costs; set policy |
| `GET /bridge/v1/skills` | list + metadata |
| `GET /bridge/v1/workspaces` | list (Mac, LM Link, remote endpoints, SSH) |
| `WSS /bridge/v1/events` | push: approval_required, research/queue progress |

### 7.4 iOS app structure

- **Code sharing:** extract a `BionicMetalCore` shared Swift library target
  (Markdown, ChatModel, ChatStatus, ToolPolicy, Providers, Tokenizer heuristic,
  Metal renderer types + MSL shaders). The macOS executable and a new
  `BionicMetaliOS` app both depend on it. This is the one real refactor; the
  alternative (copy portable files into a separate project) is cheaper now but
  forked forever — rejected.
- **Router client on iOS:** a thin HTTP client to `/bridge/v1/dispatcher`
  replaces the subprocess `RouterClient.swift` (which stays Mac-only).
- **Navigation (replaces AppKit):** `TabView` — Chat, Research, Dashboard,
  Skills, Settings. Chat uses a `NavigationStack` for session/workspace/model
  selection. Approval is a full-screen card. No native window tabs, sheets, or
  ⌘-shortcuts (iOS idioms replace them).
- **Renderer:** native SwiftUI text (GPU-composited by Core Animation,
  smooth native scrolling for free); `TextKit2`/`UITextView` for very long single-content
  transcripts. No `MTKView`, `CADisplayLink` loop, or shader management — this
  keeps VoiceOver and Dynamic Type working with zero extra code.

### 7.5 iPhone optimizations

- Native smooth scrolling (free via Core Animation; no render loop).
- Landscape master-detail for Research (report list + detail side-by-side);
  portrait stays single-column.
- Battery-aware: no always-on render loop; idle UI costs ~0 GPU/CPU.
- Larger tap targets and thumb-reach layout.

## 8. What gets cut (bloat) — explicit

- **Metal transcript renderer** (`Renderer.swift`, `MetalResources.swift`,
  `Shaders.swift`, `default.metallib`, `MTKView` + `CADisplayLink`) → Mac-only.
  The phone uses SwiftUI/TextKit2. Rationale: Metal's benefit on desktop was
  beating Electron's footprint; on iOS there is no Electron, and a texture-based
  transcript breaks VoiceOver/Dynamic Type and costs battery for no gain.
- `lms` integration + Local Model Server panel (`LMSServer.swift`,
  `ModelServerView.swift`) → replaced by a read-only "what the Mac has loaded"
  status from `/models`.
- Local on-device file/shell tool execution → remote-only via the bridge.
- Local skills editing → read-only skills view.
- Local `.bionic-metal/` session persistence → mirror the Mac.
- Local `tokenizer.json` loading → Mac-owned budgeting; phone uses heuristic +
  server-returned token counts.
- `router.py` subprocess on the phone (never existed on iOS).
- `BionicProjects.swift` (macOS Bionic project import) → dropped.
- `SSHWorkspace.swift` client code → SSH runs on the Mac; phone only selects it.
- AppKit bits: window tabs, `SheetChrome`, `ShortcutsView`; `CrashLogger` →
  `os.Logger` / OSLog.

## 9. Security summary

1. TLS (self-signed, fingerprint-pinned) for all bridge traffic.
2. One-time pairing code → bearer token for reads/streams.
3. Face ID/passcode → Secure-Enclave-signed approval payloads; Mac verifies
   signature + nonce/timestamp.
4. ATS scoped to local networking only; no public-host cleartext.
5. Gemini key never leaves the Mac.

## 10. Open calls left to the builder

- Transcript uses native SwiftUI/TextKit2, not Metal (settled — see §8 rationale).
- Exact JSON field names / message schema for `/bridge/v1/*` (settled during
  implementation; no product impact).
- Whether pairing uses a QR image, a 6-digit code, or both (my call: both).
- Release signing/notarization mirroring the Mac app's ad-hoc approach.

## 11. Effort (rough)

A project, not a small change — on the order of several weeks to parity:
shared-core extraction (refactor), the host-mode bridge + protocol, the iOS
app UI, the renderer port, pairing + Secure-Enclave approval, and
research/dashboard/skills read-only surfaces. Detailed tasking belongs to the
implementation plan that follows this approval.
