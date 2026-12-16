# Status and roadmap

Current release line: **0.34.x** (release candidate). The app is self-contained:
it bundles its own Python runtime and needs only LM Studio installed.

## Working today

Chat (local, LM Link, remote endpoints, Gemini), agent tools with approval,
deep research with citations, split transcript panes, per-pane font sizes,
workspaces (folders, LM Link devices, SSH, remote HTTP), skills, model server
management for linked devices, dispatcher routing with quota and cost tracking,
Keychain API keys, automatic server recovery.

## Pending

| Item | State | Notes |
| --- | --- | --- |
| Notarized distribution | Deferred | Ad-hoc signing; first launch needs right-click Open. Developer ID + notarytool when ready |
| Peer workspace access | Not started | Read-only browse and chat between BionicMetal instances over the LAN; design and plan written |
| CI coverage for new selftests | **Enforced** | Release gate `scripts/release_check.sh` (a CI step) fails any release whose registered selftests are not run by CI |
| Bionic parity milestones | Proposed | Workflow parity list (migration, capabilities); not scheduled |
| Open-network providers | Inactive | Endpoints for 8 providers are defined but disabled with zero models; enable with your own keys |
| Intel / Windows builds | Declined | Apple silicon only; documented as unsupported |
| Final 0.34 release tag | Pending | Promote from `v0.34.1-rc6` when the hands-on pass is signed off |

## Security posture

No listening ports, no telemetry, no idle network traffic. State under
`~/Library/Application Support/BionicMetal` is owner-only (0700/0600). The API
key lives in the login Keychain. LAN peer features, when added, stay LAN-only.
