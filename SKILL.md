---
name: dot-local-thread-repair
description: Diagnose missing existing local Codex chats or tools in Dot on Windows when the Dot plugin's generated MCP working directory may be missing. Repair a confirmed path mismatch with a scoped junction, verify the original chat from Dot, or safely undo the repair.
license: MIT
---

# Repair local Codex chat access from Dot

Run this workflow from a working local Codex chat on the Windows PC that owns the existing chat. If Dot is connected to a different PC, first establish which PC owns the chat. If the chat lives in Codex Cloud, investigate the cloud connection instead.

## Diagnose and repair

1. From this skill's directory, run `& .\scripts\Repair-CodexAppTools.ps1 -Mode Check`. `Check` is the default and is read-only. The generated MCP config can refer to an absolute nominal plugin path while the matching physical plugin is under the current Codex MSIX package's per-user redirection directory. Read the JSON `Status` and any diagnostic details. `Ready` identifies a repair candidate. For `Aligned`, `ExistingJunction`, `RelativeConfig` (for example, `cwd` is `.`), or `Blocked` (for example, conflicting paths or ambiguous discovery), skip filesystem repair and continue with any available Dot verification.
2. For `Ready`, explain the proposed junction source and target, then obtain explicit authorization unless the user has already authorized that exact repair. Run `& .\scripts\Repair-CodexAppTools.ps1 -Mode Apply` and use the managed approval mechanism if the junction is outside the writable workspace. Keep existing directories and links intact. Leave `.mcp.json`, the package, and all chat data untouched.
3. Run `& .\scripts\Repair-CodexAppTools.ps1 -Mode Check` after repair. A resolved directory establishes the filesystem result. Continue through Dot to establish whether it restored the requested chat and tools. Run `& .\scripts\Repair-CodexAppTools.ps1 -Mode Undo` for an authorized rollback of the recorded junction. The helper confirms that the junction still matches that record and preserves its target and contents.

## Verify from Dot

1. Connect Dot to the intended PC and discover its native `codex_app` tools. Use `list_threads` with `mode: "history"`, `source: "codex"`, and the connected PC's `hostId`. Follow the history cursor as needed and check archived history separately if relevant. Match the exact title of an existing local chat using this native history. If multiple local chats share the title, resolve the match with the user before sending anything. Use `read_thread` with the selected `threadId` and `hostId` to confirm the target and capture its latest turn.
2. With explicit user authorization to message that chat, use `send_message_to_thread` for the same `threadId` and `hostId`. Include a unique harmless test token and ask the target chat to choose an arbitrary short reply independently. Use `read_thread` or `wait_threads` to retrieve that new reply through Dot. Independently inspect the original chat in the local Codex app for the token and compare its actual reply with the reply Dot returns. If testing a particular tool, check that it appears or perform an authorized read-only operation in the same local chat.
3. Report the verified outcome and stop if Dot is offline, connected to another PC, lacks access, gives an ambiguous match, or cannot return a correlated reply. Describe whichever condition the evidence supports. If you can verify only the filesystem, say so and identify the missing Dot-side check.
