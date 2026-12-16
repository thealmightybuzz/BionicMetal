# Releasing BionicMetal

Run these steps in order. The release gate enforces most of them automatically.

1. **Release gate:** `./scripts/release_check.sh` must pass. It verifies that
   versions agree, the changelog has an entry for the current `VERSION`, and
   that **every registered selftest is run by CI** (network/live flags are
   allowlisted in the script).
2. **Add a selftest?** Register its flag in `BionicMetalApp.swift`, add a CI
   step for it, and only then bump. The gate fails the release otherwise.
3. **Bump versions:** `VERSION` (app) and, if the dispatcher changed,
   `Dispatcher/VERSION` plus `DispatcherCoreInfo.version` in
   `DispatcherClient.swift`.
4. **Changelog:** add `## v<app version> — <date>` to `CHANGELOG.md`; note
   dispatcher changes in `Dispatcher/CHANGELOG.md`. Headings use an em dash.
5. **Refresh `docs/ROADMAP.md`:** move completed items out of the pending table.
6. **Build and verify:** `./scripts/make_app.sh`, install to `/Applications`,
   then run the selftests from the installed bundle and smoke test chat,
   workspaces and the model server.
7. **Tag and push:** `git tag -a v<version>-rcN -m "..."` and
   `git push origin main --tags`. Promote to a final tag on the user's
   sign-off.
8. **Confirm CI:** the Actions run for the pushed commit must be green.
