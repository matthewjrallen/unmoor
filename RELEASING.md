# Release Unmoor

Unmoor follows Dockyard’s universal app, GitHub pre-release, Sparkle ZIP and branch-based Pages conventions. Build on macOS with current Xcode Command Line Tools, Python 3 with pip, Git and GitHub CLI. The installer uses a pinned DMG layout tool. Sparkle is the app’s only third-party runtime dependency.

## Prepare and publish

1. Update the semantic marketing version and independently increasing Sparkle build in `Config/Release.xcconfig`. Update the changelog under a matching `## VERSION` heading, and update relevant documentation.
2. Run `scripts/test.sh` and `scripts/build.sh`. Perform the disposable-media regression checklist when hardware is available. Commit the source on `main`.
3. From that clean commit, authenticate GitHub CLI with permission to push code and tags, manage releases, and manage the Pages site. An existing Git HTTPS credential may also be used through `scripts/github-auth.py`.
4. Run the release command. The script tests, builds, packages, signs the archive and appcast with official Sparkle tools, pushes the matching commit and version tag, verifies draft assets, publishes the pre-release, and verifies the deployed feed and assets.

```sh
scripts/github-auth.py scripts/release.sh --publish
```

Omit `--publish` to stage the app, DMG, ZIP, EdDSA signature, checksums and a signed local appcast in `dist/Unmoor-VERSION/`. Re-run the same command after an interrupted publication. Keep signed staging assets until the release and Pages deployment have been verified. A tag, archive or version that belongs to a different commit or content will stop the release. Use a new build and marketing version for any binary change after publication. The workflow supports `--stable` for a new stable release when explicitly requested.

## Signing

The original Unmoor-specific key is in macOS Keychain under the Sparkle account `unmoor`. Check its public key with `.deps/sparkle/bin/generate_keys --account unmoor -p`. It must match `SUPublicEDKey` in the bundle. Keep a secure backup under the account owner’s control. Use the dedicated key for future Unmoor releases.

For local Developer ID distribution, set `UNMOOR_SIGN_IDENTITY` to the Developer ID Application identity and `UNMOOR_NOTARY_PROFILE` to an existing `notarytool` keychain profile. Packaging signs with hardened runtime and staples notarization tickets to both the app and DMG after successful Apple submissions. The default build is ad hoc code-signed, with independent Sparkle EdDSA authentication of the ZIP and feed.

## GitHub Actions and Pages

**Build Unmoor** runs the core checks and universal build on `main` and PRs. **Publish Signed Sparkle Update** is also available by manual dispatch from `main` with the `production` environment configured:

- `UNMOOR_RELEASE_TOKEN` needs repository contents and Pages write access and must be able to trigger branch-based Pages deployments.
- `UNMOOR_SPARKLE_PRIVATE_KEY` is the exported Unmoor signing seed. Add it directly to GitHub environment secrets from an approved secure transfer. It is only written to a permission-restricted temporary file during release.

The site deploys from `gh-pages` at the branch root, with an HTTPS [appcast](https://matthewallen.me/unmoor/appcast.xml). The custom host is inherited from the account’s GitHub Pages site. Its HTTPS URL avoids the HTTP redirect on the default github.io project URL. The release workflow checks for HTTPS throughout the redirect chain, initializes Pages if the site is absent, and checks the branch source for an existing site. Stable entries have no Sparkle channel element. The Pre-release preference additionally opts into `beta`. New entries carry the marketing version, build, publication date, minimum macOS version, embedded release notes, and a signed ZIP URL. The signed feed retains existing entries.

Before promoting a release to Stable, test updating from a previous installed build on an isolated macOS account. Promotion of an already-published binary requires updating both the release flag and the existing feed channel, re-signing the feed and verifying both public endpoints. [Sparkle publishing documentation](https://sparkle-project.org/documentation/publishing/)
