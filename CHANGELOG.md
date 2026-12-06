# Changelog

## 1.0.1 — 2026-12-06

- Use the direct HTTPS GitHub Pages appcast on matthewallen.me. macOS blocks the inherited GitHub redirect used in 1.0.0 because it passes through HTTP.
- Verify HTTPS throughout deployment and handle GitHub Pages enabling itself when the release branch is first pushed.

## 1.0.0 — 2026-12-06

- Unmoor launches as a native macOS menu bar utility and detects mounted external storage automatically.
- Retro Gaming removes validated AppleDouble sidecars, Finder files and selected root metadata while preserving ROMs, archives, saves and Android configuration.
- Standard and Custom profiles, per-volume preferences, exclusions and cancellable scan previews.
- Clean & Eject handles multi-partition devices, reports partial cleaning, and offers normal ejection retry. Batch cleaning processes one physical device at a time.
- Launch at login, optional completion notifications and sound, and native Sparkle updates with Stable and Pre-release channels.
- Universal Apple Silicon and Intel distribution for macOS 14 or later. The initial pre-release uses ad hoc code signing.
