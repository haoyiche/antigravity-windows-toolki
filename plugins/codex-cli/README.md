# Codex CLI 任务调度 (`codex-cli`)

这是一个全局 Antigravity 插件，用于在任意项目中通过本地安装的 OpenAI Codex CLI（`codex.exe`）执行非交互式分析、代码审查、编码与排障任务。

## 默认配置

- **默认模型**：`gpt-6.2-sol`
- **推理深度**：`high`（日常编码/代码审查默认）或 `xhigh`（复杂算法/疑难多文件调试）
- **全局 `PATH` 封装**：`%USERPROFILE%\.local\bin\codex.cmd`（会自动定位微软商店最新版 `OpenAI.Codex` 内的 `codex.exe`，并回退到 `%USERPROFILE%\.codex\.sandbox-bin\codex.exe`）

## 如何管理

在 Antigravity 的 **Customizations** 页面中找到 **Codex CLI 任务调度 (`codex-cli`)**，可随时一键开启或关闭。
