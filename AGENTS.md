# Unmoor development

- Keep Unmoor a lightweight, native macOS menu bar utility.
- External storage data safety takes priority over all other functionality.
- Never implement broad or indiscriminate hidden-file deletion.
- Preserve legitimate ROMs, saves, emulator files and Android metadata.
- Maintain backwards compatibility with saved application settings.
- Run relevant automated tests before every release.
- Every completed version update must be committed, pushed, tagged, packaged and released on GitHub.
- Every new release must be a pre-release unless explicitly instructed otherwise.
- Every published release must have a correctly signed Sparkle appcast entry.
- Deploy the Sparkle appcast through GitHub Pages.
- Never commit private signing keys or credentials.
- Keep the changelog, README and roadmap current.
- A version update is complete once the release workflow has finished or any genuine external blockers have been reported.
- Use temporary directories and mocked devices for automated tests. Physical-device regression testing is limited to deliberately selected disposable media.
