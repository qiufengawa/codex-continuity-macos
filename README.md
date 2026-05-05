# Codex Continuity for macOS

[中文说明](README.zh-CN.md)

Codex Continuity is a native macOS utility for keeping local Codex CLI sessions usable when switching API providers. It reads Codex's local JSONL session logs, diagnoses why native `codex resume` may fail, and can safely synchronize historical session metadata to the currently configured provider.

The app is built as a **Universal 2** macOS application, so it runs natively on both Intel Macs and Apple Silicon Macs.

## Why this exists

Codex CLI session resume can be fragile after switching `model_provider` values. A session may have been created under one provider, while your current `~/.codex/config.toml` uses another. In that case, `codex resume <session-id>` may fail because the old provider name is missing, incompatible, or unable to read the response chain.

Codex Continuity gives you a small GUI to inspect and repair that local continuity layer without pasting huge transcripts into a new chat.

## Features

- Native SwiftUI macOS app.
- No Python runtime required.
- Universal 2 binary: `x86_64` + `arm64`.
- Lists local Codex sessions from `~/.codex/sessions`.
- Optional archived-session scanning.
- Lightweight session preview and detailed metadata view.
- Native resume command generation.
- Resume-risk diagnosis for provider mismatch, missing provider definitions, disabled response storage, aborted turns, and stream errors.
- Provider synchronization:
  - previews changes first,
  - backs up touched files,
  - updates agent provider references,
  - updates session `session_meta.model_provider` to the currently active provider.
- Exports a lightweight restoration prompt when native resume is not viable.
- True transparent app icon.

## Requirements

- macOS 12 or later.
- Codex CLI local data under `~/.codex`.
- Xcode Command Line Tools only if you want to build from source.

The released app does **not** require Python.

## Download

Download the latest `Codex Continuity.app.zip` from the [Releases](../../releases) page.

After unzipping, open `Codex Continuity.app`.

If macOS warns about an unidentified developer, right-click the app and choose **Open**. This project currently uses ad-hoc local signing, not Apple notarization.

## Build from source

```bash
./build_app.sh
```

The script builds a Universal 2 app and writes:

```text
dist/Codex Continuity.app
dist/Codex Continuity.app.zip
```

To sign and package locally:

```bash
codesign --force --deep --sign - "dist/Codex Continuity.app"
cd dist
zip -r "Codex Continuity.app.zip" "Codex Continuity.app"
```

The included `build_app.sh` already creates the `.app`; release packaging can also be done with `ditto`:

```bash
ditto -c -k --sequesterRsrc --keepParent \
  "dist/Codex Continuity.app" \
  "dist/Codex Continuity.app.zip"
```

## Typical workflow

1. Open Codex Continuity.
2. Select a local Codex session.
3. Click **Diagnose /resume Risk** to understand whether native resume is likely to work.
4. Click **Native Resume Command** and try the generated `codex resume ...` command.
5. If needed, click **Preview Sync** to inspect provider metadata changes.
6. Click **Sync to Current Provider** only when the preview looks correct.
7. If native resume is still not viable, export or copy the restoration prompt.

## Safety model

Codex Continuity is intentionally local-first:

- It reads local Codex JSONL logs directly.
- It does not upload your session history.
- Provider synchronization creates backups before modifying files.
- The app targets `~/.codex` and does not require a server component.

## What gets modified

Only when you explicitly click **Sync to Current Provider**, the app may update:

- `~/.codex/agents/*.toml`
- `~/.codex/sessions/**/rollout-*.jsonl`

A backup folder is created under `~/.codex/provider-sync-backup-YYYYMMDD-HHMMSS`.

## Project structure

```text
Sources/CodexContinuityApp.swift   Native SwiftUI app
assets/logo.png                    Transparent app icon source
build_app.sh                       Universal 2 app builder
README.md                          English documentation
README.zh-CN.md                    Chinese documentation
```

## License

MIT
