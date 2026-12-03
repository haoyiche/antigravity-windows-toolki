---
name: codex-cli
description: >-
  Delegates non-interactive coding, analysis, debugging, or code review tasks
  to the local OpenAI Codex CLI (`codex.exe`) using model `gpt-6.2-sol` with
  `high` or `xhigh` reasoning effort. Use when the user asks to run Codex CLI,
  hand off a task or code review to Codex, or pair Antigravity planning with
  Codex execution.
---

# Codex CLI Delegation Skill

Run local OpenAI Codex CLI non-interactively via the bundled UTF-8-safe
runner script [run-codex.ps1](./scripts/run-codex.ps1) (which automatically
resolves the latest `OpenAI.Codex` desktop binary and reuses `~/.codex/auth.json`).

## Model & Reasoning Effort Defaults

- **Model**: Always use `-Model gpt-6.2-sol` unless the user specifies another model.
- **Reasoning Effort (`-Effort`)**:
  - `high` (default): Routine coding, refactoring, file inspection, targeted fixes, and standard code reviews.
  - `xhigh`: Hard algorithm/architecture debugging, tricky multi-file bugs, or whenever the user asks for deep/xhigh reasoning.

## Sandbox & Execution Rules

1. **Run outside Antigravity's terminal sandbox**: Calling `codex.exe` requires network access (OpenAI API via local proxy `HTTP_PROXY`/`HTTPS_PROXY`), WindowsApps binary access, and `~/.codex/auth.json`, so execute `run-codex.ps1` with `BypassSandbox: true`.
2. **Choose the minimal Codex sandbox**:
   - `-Sandbox read-only` (default): Code reading, diagnosis, architecture review, and `review` mode.
   - `-Sandbox workspace-write`: When the user explicitly asks Codex to edit files or run tests inside `-WorkDir`.
   - Never pass `--dangerously-bypass-approvals-and-sandbox` unless the user explicitly demands it.
3. **Keep Antigravity's context lean**:
   - Write long prompts to a temporary UTF-8 file and pass `-PromptFile <path>` (avoid long inline escaping).
   - Pass `-OutputFile <path>` so Codex writes its final clean answer to a file, and inspect only that final file (or a capped tail of stdout) instead of dumping verbose streaming logs into context.
   - Follow phased execution: delegate one focused, verifiable sub-task at a time and verify the result (e.g. `git diff` / tests) before reporting back.

## Common Commands

Preflight check (no API call):
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.gemini\config\plugins\codex-cli\skills\codex-cli\scripts\run-codex.ps1" -CheckOnly
```

Read-only analysis (`gpt-6.2-sol`, `high`):
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.gemini\config\plugins\codex-cli\skills\codex-cli\scripts\run-codex.ps1" -WorkDir "<project_dir>" -Model gpt-6.2-sol -Effort high -Sandbox read-only -PromptFile "<prompt.txt>" -OutputFile "<result.md>"
```

Deep edit/debugging (`gpt-6.2-sol`, `xhigh`, `workspace-write`):
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.gemini\config\plugins\codex-cli\skills\codex-cli\scripts\run-codex.ps1" -WorkDir "<project_dir>" -Model gpt-6.2-sol -Effort xhigh -Sandbox workspace-write -PromptFile "<prompt.txt>" -OutputFile "<result.md>"
```

Code review on a Git repo:
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.gemini\config\plugins\codex-cli\skills\codex-cli\scripts\run-codex.ps1" -Mode review -WorkDir "<repo_dir>" -Model gpt-6.2-sol -Effort high -OutputFile "<review.md>"
```

Resume last Codex session:
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.gemini\config\plugins\codex-cli\skills\codex-cli\scripts\run-codex.ps1" -Mode resume -WorkDir "<project_dir>" -Model gpt-6.2-sol -Effort high -Sandbox workspace-write -PromptFile "<followup.txt>" -OutputFile "<result.md>"
```
