# Codex Continuity for macOS

[English README](README.md)

Codex Continuity 是一个原生 macOS 小工具，用来解决频繁切换 Codex CLI API Provider 后，本地历史会话难以继续 `codex resume` 的问题。它会读取 Codex 本机 JSONL 会话日志，诊断原生恢复失败风险，并可以把历史会话 metadata 安全同步到当前正在使用的 provider。

这个 App 是 **Universal 2**，同时原生支持 Intel Mac 和 Apple Silicon Mac，也就是 M 系列芯片。

## 为什么需要它

Codex CLI 的会话恢复和本地 JSONL 里的 `session_meta.model_provider` 强相关。如果旧会话是用某个 provider 创建的，而你现在的 `~/.codex/config.toml` 已经切到另一个 provider，那么：

```bash
codex resume <session-id>
```

可能因为 provider 缺失、不兼容、或者无法读取 response chain 而失败。

Codex Continuity 提供一个图形界面，帮助你检查、诊断和修复这些本地连续性问题，而不是复制一大段历史对话给 AI 概括。

## 功能

- 原生 SwiftUI macOS App。
- 不需要 Python 运行环境。
- Universal 2：同时包含 `x86_64` 和 `arm64`。
- 读取 `~/.codex/sessions` 下的本地 Codex 会话。
- 可选包含归档会话。
- 会话预览和详情查看。
- 生成原生 `codex resume` 命令。
- 诊断恢复风险：provider 不一致、provider 定义缺失、response storage 关闭、中断回合、stream 错误等。
- Provider 同步：
  - 先预览变更，
  - 修改前自动备份，
  - 同步 agent provider 引用，
  - 同步 session JSONL 里的 `session_meta.model_provider`。
- 当原生恢复不可用时，导出轻量恢复提示词。
- 真透明背景 App 图标。

## 系统要求

- macOS 12 或更高版本。
- 本机存在 Codex CLI 数据目录 `~/.codex`。
- 只有从源码构建时才需要 Xcode Command Line Tools。

发布版 App **不需要 Python**。

## 下载

从 [Releases](../../releases) 页面下载最新的 `Codex Continuity.app.zip`。

解压后打开 `Codex Continuity.app`。

如果 macOS 提示“无法验证开发者”，可以右键 App，选择 **打开**。目前项目使用本地 ad-hoc 签名，没有走 Apple notarization。

## 从源码构建

```bash
./build_app.sh
```

脚本会构建 Universal 2 App，并输出：

```text
dist/Codex Continuity.app
dist/Codex Continuity.app.zip
```

本地签名和打包示例：

```bash
codesign --force --deep --sign - "dist/Codex Continuity.app"
cd dist
ditto -c -k --sequesterRsrc --keepParent \
  "Codex Continuity.app" \
  "Codex Continuity.app.zip"
```

## 推荐使用流程

1. 打开 Codex Continuity。
2. 选择一个本地 Codex 会话。
3. 点击 **诊断 /resume 风险**，确认原生恢复是否可行。
4. 点击 **原生恢复命令**，优先尝试生成的 `codex resume ...` 命令。
5. 如有需要，点击 **预览同步** 查看 provider metadata 会如何变更。
6. 确认无误后，再点击 **同步到当前 Provider**。
7. 如果原生恢复仍不可用，再导出或复制轻量恢复提示词。

## 安全模型

Codex Continuity 以本地优先为原则：

- 直接读取本机 Codex JSONL 日志。
- 不上传你的历史会话。
- Provider 同步前会自动创建备份。
- 不需要服务端组件。

## 什么情况下会修改文件

只有当你明确点击 **同步到当前 Provider** 时，App 才可能修改：

- `~/.codex/agents/*.toml`
- `~/.codex/sessions/**/rollout-*.jsonl`

备份会保存在：

```text
~/.codex/provider-sync-backup-YYYYMMDD-HHMMSS
```

## 项目结构

```text
Sources/CodexContinuityApp.swift   原生 SwiftUI App
assets/logo.png                    透明 App 图标源文件
build_app.sh                       Universal 2 构建脚本
README.md                          英文说明，默认入口
README.zh-CN.md                    中文说明
```

## License

MIT
