---
name: phased-execution
description: >-
  Enforces phased, small-step execution, strict context budgeting, and clean
  conversation handoffs. Use when working on multi-step engineering tasks,
  large codebases, iterative debugging, or when the user asks to proceed
  phase by phase without overloading the context window.
---

# Phased Execution & Context Hygiene

Follow this workflow to complete complex tasks reliably in small, verifiable
increments while keeping the context window lean and avoiding long single-turn
stalls.

## 1. Decompose Before Acting

- Split the request into **2 to 5 small, independently verifiable phases**
  (for example: Phase 1 locate root cause → Phase 2 minimal edit in module A
  → Phase 3 targeted test → Phase 4 next module).
- Present the phase list in at most 5 short lines, state what **Phase 1**
  will cover, and execute **only the current phase** unless the user
  explicitly asks to run multiple phases continuously.

## 2. Context Diet (Keep Every Turn Light)

- **Search before reading**: Locate exact files and line ranges first; read
  only the needed sections instead of dumping entire large files.
- **Cap tool output**: Always filter or truncate verbose logs/command output
  (e.g., `Select-Object -Last 40`, `head`, `tail`, targeted `grep`/`Select-String`).
- **Avoid redundant state**: Do not re-read unchanged files or paste long
  unchanged code blocks in chat replies.
- **Keep media minimal**: When working with images/plots (e.g., CV/vision
  projects), inspect only the 1–2 files needed for the current phase.

## 3. Phase Gate & Pause

At the end of each phase:
1. Run a fast, targeted verification for the current phase only.
2. Report concisely (3–5 bullets):
   - What was completed in this phase
   - Files modified (with clickable links)
   - Verification result
   - Proposed next phase
3. Stop and ask the user to confirm before starting the next phase.

## 4. Context Checkpoint & Fresh-Conversation Handoff

Whenever a conversation exceeds ~8–10 turns, accumulates heavy tool output or
multiple images, or finishes a major milestone:
- Recommend running `/compact` to compress the context window, **or**
- Provide a compact **Handoff Block** (under 10 lines) so the user can open
  a brand-new conversation without losing state:

```markdown
### 阶段交接摘要
- **目标**：<一句话目标>
- **已完成**：<已验证的阶段与结论>
- **关键文件**：<核心文件路径与函数名>
- **当前卡点/注意事项**：<已知约束或坑点>
- **下一阶段任务**：<新对话第一步要做的具体事项>
```
