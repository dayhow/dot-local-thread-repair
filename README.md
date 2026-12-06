# Dot Local Thread Repair

Windows 로컬 Codex에서 기존 채팅을 Dot으로 찾을 수 없거나 도구가 사라졌다면, 이 스킬로 executor 플러그인의 시작 오류를 진단할 수 있습니다. 복구 대상은 최근 시작 로그에 `EEXIST`와 `mkdir … codex-app-tools/skills`가 함께 기록되고, 해당 `codex-app-tools` 정션이 현재 사용자용 Codex MSIX 플러그인을 가리키는 경우입니다.

## 설치 및 사용

**GitHub에서 설치하려면** 로컬 Codex에 “이 GitHub 링크의 스킬을 `dot-local-thread-repair`라는 이름으로 설치해 줘”라고 요청하고 저장소 주소를 함께 전달하세요. [Dot Local Thread Repair 저장소](https://github.com/dayhow/dot-local-thread-repair)

직접 설치하려면 저장소나 GitHub ZIP에서 얻은 `dot-local-thread-repair` 폴더 전체를 `~/.codex/skills/`에 복사하세요. `CODEX_HOME`을 별도로 지정했다면 그 아래 `skills`를 사용하세요. 설치된 폴더에 `SKILL.md`와 `scripts/`가 바로 보여야 합니다. 이전 버전에서 업그레이드한다면 기존 복구 기록과 백업을 보관하세요.

1. 문제가 생긴 채팅을 보유한 Windows PC에서 같은 사용자 계정으로 Codex를 열고 새 로컬 채팅을 시작하세요. 예를 들어 “`$dot-local-thread-repair` Dot에서 기존 로컬 채팅 ‘디자인 검토’가 검색되지 않습니다. 먼저 진단해 주세요”라고 요청하세요.
2. `Check`가 `Repairable`을 반환하면 `Apply`를 실행해 일치하는 정션을 같은 상위 폴더에 고유한 백업 이름으로 옮길 수 있습니다. 오류 발생 후 10분 이내에만 적용되며, 더 최근 시작 또는 연결 상태 로그가 있으면 그 로그를 기준으로 판단합니다. 백업은 되돌리기에 필요하니 그대로 보관하세요.
3. Codex가 executor를 다시 시작하면 `Verify`로 복구 로그를 확인하세요. 자동 재시도를 기다리거나 Codex를 다시 시작할 수 있습니다.
4. Dot을 해당 PC에 연결하고 기존 채팅을 읽기 전용으로 검색하세요. Dot의 검색 결과에서 정확한 제목과 채팅 ID가 원래 로컬 채팅의 정보와 일치해야 합니다. 로그나 파일 상태만 확인했다면 결과는 로컬 검증으로 기록하세요.

대상 채팅의 위치를 기준으로 실행할 PC를 결정하세요. Codex Cloud 채팅은 클라우드 연결을 확인하세요. PC가 오프라인이거나 Dot이 다른 PC에 연결되어 있으면 해당 PC에 다시 연결한 뒤 조회하세요.

**Dot 확인 요청 예시**

> 회사 PC의 Codex 채팅 목록에서 ‘디자인 검토’라는 정확한 제목을 찾아 해당 채팅 ID를 알려 줘. 이 PC를 조회할 수 없거나 제목이 중복되면 알려 줘. 목록만 조회해 줘.

동명이 있는 경우 로컬 Codex에서 별도로 확인한 ID로 일치 여부를 판단하세요.

## Install and use

This Windows Codex skill diagnoses missing local chats or tools in Dot. It can repair an executor startup failure when a recent log records `EEXIST` for `mkdir … codex-app-tools/skills` and the affected junction points to the current user's packaged Codex MSIX plugin.

Ask local Codex to install the GitHub repository as `dot-local-thread-repair`, or copy the entire skill folder into `~/.codex/skills/` (or `CODEX_HOME/skills/` when configured). Extract downloaded ZIPs first. The installed directory should directly contain `SKILL.md` and `scripts/`. Keep repair receipts and backups when upgrading. [Dot Local Thread Repair repository](https://github.com/dayhow/dot-local-thread-repair)

1. Open a new local Codex chat on the Windows PC that owns the affected chat, under the same Windows user account. Ask “`$dot-local-thread-repair` Diagnose why Dot cannot find my existing local chat ‘Design review’.”
2. When `Check` reports `Repairable`, run `Apply` to rename the matching junction to a unique backup beside the original path. The collision must be within the last 10 minutes and still be the latest recognized executor or launch event. Keep the backup for rollback.
3. Wait for the executor to retry or restart Codex, then run `Verify` to check the local recovery log.
4. Connect Dot to the intended PC. Ask Dot to list that PC's Codex chats and return the exact title and chat ID. Cross-check both against the original chat's metadata in local Codex. For duplicate titles, use the independently obtained local ID to identify the match. Limit the test to chat listings. A local recovery log establishes local recovery only.

Use the chat's location to select the PC. A Codex Cloud chat uses the cloud connection. If Dot cannot reach the intended PC, reconnect before testing discovery.

## PowerShell

설치된 스킬 폴더에서 필요한 명령을 실행하세요. `Check`와 `Verify`는 읽기 전용이며 기본 모드는 `Check`입니다. Run the appropriate command from the installed skill directory. `Check` and `Verify` are read-only. The default mode is `Check`.

```powershell
& .\scripts\Repair-CodexAppTools.ps1 -Mode Check
& .\scripts\Repair-CodexAppTools.ps1 -Mode Apply
& .\scripts\Repair-CodexAppTools.ps1 -Mode Verify
& .\scripts\Repair-CodexAppTools.ps1 -Mode Undo
```

| 결과 / Status | 의미 / Meaning |
|---|---|
| `Repairable` | 최근 시작 오류와 일치하는 정션을 확인했습니다. A recent startup failure and matching junction were confirmed. |
| `Renamed`, `BackupPresent` | 정션 백업을 만들었거나 이미 발견했습니다. `BackupPath`에 위치가 표시됩니다. The junction was renamed to a backup, or a backup already exists. `BackupPath` identifies it. |
| `ExecutorRecovered`, `PendingVerification` | 정션 이름을 바꾼 뒤 Local Work executor의 rendezvous 연결을 로그에서 확인했거나 추가 로그가 필요합니다. The local log confirms a rendezvous connection after the rename, or further evidence is needed. |
| `Ready`, `Aligned`, `ExistingJunction`, `RelativeConfig` | 경로 진단 결과입니다. These describe the configured path. A path finding alone does not qualify for Apply. |
| `Blocked` | `Detail`에서 이유를 확인하세요. Read `Detail` for the reason the requested operation could not proceed. |
| `Undone`, `NothingToUndo` | 이전 버전의 소유 기록으로 정션을 제거했거나 기록이 없습니다. Undo removed a junction identified by an earlier version's receipt, or no receipt was found. |

## 되돌리기 · Rollback

- **현재 버전의 `Apply`를 되돌리려면** 출력의 `BackupPath`를 보관하세요. Codex를 완전히 종료하고 executor가 해당 경로를 사용하지 않는 상태에서만 작업하세요. 백업이 원래 위치와 같은 상위 폴더에 있는 정션이고 여전히 같은 플러그인을 가리키며, 원래 위치에 항목이 없음을 확인한 뒤 백업 이름을 `codex-app-tools`로 되돌리세요. 원래 위치에 새 항목이 있으면 백업과 새 항목을 모두 보존하세요.
- **이전 버전이 만든 정션을 제거하려면** `-Mode Undo`를 사용하세요. 원래 정션과 일치하는 소유 기록 `codex-app-tools.dot-local-thread-repair.json`이 필요합니다. 필요한 Undo는 스킬을 제거하기 전에 실행하세요.
- **To roll back the current version's `Apply`**, retain the reported `BackupPath`. Fully quit Codex and ensure the executor has stopped writing to that location. Confirm that the backup is a sibling junction still pointing to the same plugin and that the original name is vacant, then rename the junction back to `codex-app-tools` in place. If any entry now occupies the original name, preserve both entries.
- **To remove a junction created by an earlier version**, use `-Mode Undo` with its matching `codex-app-tools.dot-local-thread-repair.json` ownership receipt in place. Run any required Undo before uninstalling the skill.

Keep the original sibling backup name, `codex-app-tools.dot-local-thread-repair.backup-<UTC timestamp>-<unique ID>`, until verification or an intentional restore.

Codex 업데이트 후 문제가 다시 생기면 `Check`부터 실행하세요. 공개 이슈에는 `Status`와 개인정보를 가린 `Detail`을 공유하세요. After a Codex update, start with `Check` again. Redact Windows usernames and personal paths from public reports.

Inspired by [OpenAI Codex issue #61670](https://github.com/openai/codex/issues/61670). Released under the [MIT License](LICENSE).
