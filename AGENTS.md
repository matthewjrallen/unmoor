# Unmoor — Agent instructions

Lightweight native macOS menu bar utility for cleaning macOS metadata from external storage and safely ejecting it. macOS 14+, Universal. External storage data safety takes priority over all other functionality.

## Agent workflow

- Read this file, applicable nested instructions, README, roadmap and relevant architecture/build/release documentation before editing. Inspect the implementation rather than guessing paths or APIs.
- Keep changes scoped to the requested issue or milestone. Preserve user edits; never silently stash, reset, discard or overwrite unrelated work.
- Start from the latest origin/main in a separate task branch or worktree. Reuse existing task branches where appropriate. Use `release/<version>` for planned version updates, `hotfix/<version>` for hotfix releases, and `feature/<name>`, `fix/<name>` or `docs/<name>` otherwise. Avoid overlapping worktrees and coordinate concurrent agents.
- Review the diff, run relevant checks, update documentation and changelog as appropriate, and commit only task-related changes. Push the branch and open a PR to main with a summary, tests, limitations and relevant issue links. Leave it open for Matthew to review and merge unless explicitly instructed otherwise. Never push directly to main, bypass protection, force-push or rewrite published history. If blocked, report the blocker.
- Keep native macOS UI conventions, keyboard navigation, accessibility, responsive layout and light/dark appearance. Prefer existing services, Apple frameworks and pinned dependencies; avoid unrelated rewrites or new dependencies. Preserve settings, data and bundle identity. Do not add telemetry, mandatory accounts or change licensing without approval.
- Use isolated fixtures and temporary directories for tests. Do not report unperformed checks as passed. Report the branch, PR URL, tests actually run and remaining manual checks.

## Release gate

- Documentation-only and non-versioned work must not bump versions, tag builds or publish releases. For requested version updates, inspect existing versions, milestones and tags; keep marketing version, increasing build number, tag, assets and update metadata consistent.
- Before merge, build/test and stage local artifacts only. Publish only from the reviewed release commit on main after the PR is merged and validation succeeds, following the project-specific release policy below. Older instructions to commit directly to main are superseded by this PR-first gate. Report any conflicting release automation; do not bypass the gate.
- Preserve published tags/assets, bundle ID, signing identity, public key and feed URL. Never expose private keys, credentials or signing secrets, generate replacement keys for existing installations, or claim signing/notarisation that did not occur. If credentials, toolchain or hardware are unavailable, report the blocker rather than invent results.
- For Sparkle releases, sign the exact final ZIP and feed using the established tooling; verify archive signature, version/build, checksum, download URL and deployed HTTPS feed. Keep previous entries intact. Distinguish ad hoc macOS signing from Sparkle signing and Apple notarisation.

## Project-specific requirements

- Read [README.md](README.md), [RELEASING.md](RELEASING.md), [Tests/Manual-Regression.md](Tests/Manual-Regression.md), changelog and roadmap. Reuse SwiftUI, Disk Arbitration, ServiceManagement and Sparkle; keep runtime dependencies minimal.
- Never implement broad hidden-file deletion. Preserve legitimate ROMs, saves, emulator files, artwork, Android metadata (including .nomedia) and other user data. Validate AppleDouble headers; only remove selected, recognised metadata. Volume Trash requires explicit confirmation every time.
- Exclude internal/startup disks, network shares, disk images, Time Machine and recovery volumes; skip ambiguous physical storage, symlinks and other mounted filesystems. Verify identity and mount boundaries before any deletion or eject; handle read-only media, sibling partitions and permission failures.
- Never report Safe to disconnect before macOS confirms ejection; distinguish partial cleaning from ejection results. No forced unmount, automatic destructive retry or permission escalation. Keep scan previews, preferences and backwards compatibility.
- Run `scripts/test.sh` and `scripts/build.sh`. Use temporary filesystem fixtures and mocked devices. Physical-device checks are limited to deliberately selected disposable media; never test deletion on the user's actual ROM library.

## Unmoor release policy

- Every completed version update is intended to be committed, pushed via PR, tagged, packaged and published as a pre-release after merge. Update Config/Release.xcconfig, changelog, README and roadmap where appropriate.
- Follow RELEASING.md: `scripts/github-auth.py scripts/release.sh --publish` only from the reviewed merged commit. Local staging omits --publish. Preserve universal DMG/ZIP, signatures/checksums, existing unmoor Keychain signing identity and https://matthewallen.me/unmoor/appcast.xml on gh-pages.
- Preserve beta channel for pre-releases; stable only with explicit approval and verified update testing. A version update is complete once the established release workflow succeeds or genuine external blockers are reported.
