---
name: dot-local-thread-repair
description: Diagnose missing existing local Codex chats or tools in Dot on Windows when the Dot plugin's generated MCP working directory may be missing. Run a read-only path check, verify the original chat from Dot when available, or undo a junction recorded by an earlier version.
license: MIT
---

# Diagnose local Codex chat access from Dot

Run this workflow from a working local Codex chat on the Windows PC that owns the existing chat. If Dot is connected to a different PC, first establish which PC owns the chat. If the chat lives in Codex Cloud, investigate the cloud connection instead.

## Diagnose

1. From this skill's directory, run `& .\scripts\Repair-CodexAppTools.ps1 -Mode Check`. `Check` is the default and is read-only.
2. Report the JSON `Status` and relevant detail. `Ready` means the absolute path in the generated MCP configuration is missing and the matching plugin was found in the Codex MSIX package's per-user redirection directory. `Aligned` and `ExistingJunction` indicate a resolved path. `RelativeConfig` indicates that the configuration uses a relative path. For `Blocked`, report the reason in `Detail`. Continue with any available Dot verification.

## Undo a previously recorded junction

For an authorized rollback of a junction created by an earlier version, run `& .\scripts\Repair-CodexAppTools.ps1 -Mode Undo`. The helper confirms the junction still matches its ownership receipt before removing it and preserves the target and its contents.

## Verify from Dot

1. Connect Dot to the intended PC and discover its native `codex_app` tools. Use `list_threads` with `mode: "history"`, `source: "codex"`, and the connected PC's `hostId`. Follow the history cursor as needed and check archived history separately if relevant. Match the exact title of an existing local chat using this native history. If multiple local chats share the title, resolve the match with the user before sending anything. Use `read_thread` with the selected `threadId` and `hostId` to confirm the target and capture its latest turn.
2. With explicit user authorization to message that chat, use `send_message_to_thread` for the same `threadId` and `hostId`. Include a unique harmless test token and ask the target chat to choose an arbitrary short reply independently. Use `read_thread` or `wait_threads` to retrieve that new reply through Dot. Independently inspect the original chat in the local Codex app for the token and compare its actual reply with the reply Dot returns. If testing a particular tool, check that it appears or perform an authorized read-only operation in the same local chat.
3. Report the verified outcome and stop if Dot is offline, connected to another PC, lacks access, gives an ambiguous match, or cannot return a correlated reply. Describe whichever condition the evidence supports. If you can verify only the filesystem, say so and identify the missing Dot-side check.
