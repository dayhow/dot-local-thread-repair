---
name: dot-local-thread-repair
description: Diagnose and repair missing local Codex chats or tools in Dot on Windows when executor startup fails with EEXIST while creating codex-app-tools/skills through a junction to the packaged plugin. Verify local recovery and check chat discovery from Dot.
license: MIT
---

# Repair local Codex chat access from Dot

대상 채팅이 있는 Windows PC에서 진단하세요. 복구 후에는 로컬 executor 시작과 Dot의 읽기 전용 채팅 조회를 각각 확인하세요.

Run from a working local Codex chat on the Windows PC that owns the affected chat, under the same Windows user account. Establish the intended host before diagnosing. For a Codex Cloud chat, investigate the cloud connection. For an offline or different Windows PC, report which host is needed.

## Check and apply

1. From the skill directory, run `& .\scripts\Repair-CodexAppTools.ps1 -Mode Check`. Check is read-only. `Repairable` requires a startup error showing `EEXIST` for `mkdir … codex-app-tools/skills` within the last 10 minutes and a matching junction to the current user's Codex MSIX plugin. A newer recognized executor or launch event supersedes the collision. Path-only results such as `Ready`, `Aligned`, `ExistingJunction`, and `RelativeConfig` are diagnostic. If `Blocked`, read its `Detail` and preserve the existing entries.
2. For an authorized repair, run the helper with `-Mode Apply`. It rechecks the evidence and renames the matching junction to a uniquely named backup alongside the original. Preserve the reported `BackupPath` and its name for manual rollback. Preserve earlier versions' `codex-app-tools.dot-local-thread-repair.json` ownership receipts.
3. After the executor has had time to restart, run the read-only `-Mode Verify`. `ExecutorRecovered` confirms a Local Work executor rendezvous connection logged after the rename. If `PendingVerification`, let Codex retry or restart Codex and recheck. Report local recovery separately from the Dot result below.

## Verify discovery from Dot

1. Obtain the exact title and ID of the original chat independently from local Codex metadata, for example through the native chat listing on the originating PC. Connect Dot to that PC and discover its native `codex_app` tools.
2. From Dot, call `list_threads` with `mode: "history"`, `source: "codex"`, and the intended PC's `hostId`. Follow `nextCursor` as needed and use a separate `archived: true` query if relevant. Compare both title and ID with the independently obtained local metadata. Use the ID to distinguish duplicate titles. Keep this verification to listing metadata. Do not open or read chat contents, send test messages, or run work in the target chat.
3. Report Dot discovery as verified only after an exact host, title, and ID match. If the intended host is unavailable, lookup is ambiguous, or the native listing is inaccessible, report the limitation and any confirmed local result.

## Undo

For an authorized removal of a junction created by an earlier version, run the helper with `-Mode Undo`. The junction must match its ownership receipt.

For an authorized rollback of a current `Apply`, use the reported backup in accordance with [the rollback instructions](README.md#되돌리기--rollback). Restore the sibling junction in place only with Codex fully quit, the executor stopped, the junction's target confirmed, and the original name vacant. Preserve both entries if anything now occupies the original name.

Keep backup paths locally and redact user names and personal paths when sharing results.
