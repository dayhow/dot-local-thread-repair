# Dot Local Thread Repair

A Windows Codex skill for an existing local chat that Dot cannot find, or whose tools disappear, when the generated MCP working directory points to a missing plugin path. A Codex MSIX installation can place the actual plugin in a per-user redirected directory. The skill starts with a read-only diagnosis and can create a junction when the helper confirms the mismatch and you authorize the repair.

## 빠른 시작

**GitHub 링크로 설치하기:** GitHub에서 이 스킬을 보고 있다면 저장소(또는 `SKILL.md`가 있는 폴더) 주소를 복사해 로컬 Codex에 **“이 GitHub 링크의 스킬을 `dot-local-thread-repair`라는 이름으로 설치해 줘: https://github.com/dayhow/dot-local-thread-repair”**라고 요청하세요. 설치가 끝나면 아래 2단계부터 진행하세요. 직접 설치하려면 1단계부터 시작하세요.

**적용 대상은 Windows PC의 로컬 Codex 채팅방입니다.** 찾으려는 방이 Codex 클라우드에 있다면 이 스킬을 설치하거나 실행할 필요가 없습니다. 기준은 Dot에게 요청하는 기기가 아니라 **대상 채팅방이 어디에서 실행되는지**입니다.

**어디에서 실행하나요?** 채팅방이 있는 Windows PC를 켜고, 같은 사용자 계정의 Codex 데스크톱 앱에서 원래 방이 열리는지 확인하세요. 집과 회사에 PC가 각각 있으면 문제가 생긴 PC에서 진단하세요. Dot에 PC가 오프라인으로 표시되면 PC를 연결한 뒤 다시 조회하세요.

1. 이 `dot-local-thread-repair` 폴더 전체를 `~/.codex/skills/dot-local-thread-repair`에 복사하세요. `CODEX_HOME`을 별도로 설정했다면 그 아래 `skills` 폴더에 복사하세요.
2. 원래 채팅이 있는 Windows PC에서 **로컬 Codex**를 열고 새 채팅을 시작하세요. 예를 들어 `$dot-local-thread-repair Dot에서 기존 로컬 채팅 “채팅 제목”이 검색되지 않습니다. 먼저 진단해 주세요.`라고 요청하세요.
3. 경로 불일치가 확인되면 Codex가 제시한 연결 경로와 대상을 확인한 뒤 복구를 승인하세요. 복구 후에는 Dot에서 정확한 제목으로 원래 채팅을 찾고, 테스트 문구와 답변이 로컬 Codex의 같은 채팅에도 나타나는지 확인하세요.

GitHub ZIP을 받았다면 압축을 풀고 설치하세요. 설치 후 `dot-local-thread-repair/SKILL.md`와 `dot-local-thread-repair/scripts/`가 바로 보여야 합니다. 평소에는 방마다 스킬을 실행할 필요가 없습니다.

**Dot에서 확인하는 예시** — 아래에서 PC 이름과 방 제목을 바꿔 사용하세요. 테스트 요청은 해당 채팅의 대화 기록에 남습니다.

> 회사 PC의 로컬 Codex에서 ‘디자인 검토’ 방을 찾아줘. 같은 이름이 하나일 때만 그 방에 ‘연결 확인 T-731’과 함께 임의의 단어 하나를 답해 달라고 한 번 보내고, 실제 답을 여기로 가져와 줘. 회사 PC를 조회할 수 없거나 같은 이름이 여럿이면 멈추고 알려줘.

원래 로컬 방을 열어 테스트 문구가 도착했는지, 그 방에서 답한 단어가 Dot이 가져온 단어와 일치하는지 확인하세요. 다른 테스트에서는 새 확인 번호를 사용하세요.

## Install and use

On GitHub, copy the URL of the repository or folder containing `SKILL.md`. Ask local Codex: **“Install the skill at this GitHub URL as `dot-local-thread-repair`: https://github.com/dayhow/dot-local-thread-repair.”** Then continue at step 2. For manual installation, start at step 1.

This skill applies only to local Codex chats on Windows. Skip it for a Codex Cloud chat. The location of the target chat determines whether the skill applies, regardless of where you use Dot.

1. Copy the entire `dot-local-thread-repair` folder into `~/.codex/skills/`. If you set `CODEX_HOME`, use its `skills` directory instead.
2. Start a new local Codex chat on the Windows PC that owns the existing chat. Ask `$dot-local-thread-repair Diagnose why Dot cannot find my existing local chat “chat title”.`
3. If diagnosis confirms the mismatch, review the proposed junction and authorize the repair. Verify from Dot using the exact chat title and correlate a test token and reply with the original chat in the local Codex app. Ask the skill to roll back the recorded junction if needed.

A relative working directory such as `.`, conflicting paths, or ambiguous plugin discovery stops this workaround. Dot access also depends on the intended PC being online, connected, and accessible. Cloud chats use a separate connection. Behavior across multiple PCs has yet to be verified.

## 직접 실행 및 결과 해석 · PowerShell reference

대부분은 위의 자연어 요청으로 충분합니다. 직접 진단하려면 **설치한 스킬 폴더에서** PowerShell을 열고 아래 한 줄을 실행하세요. From the installed skill directory, run the read-only check first.

```powershell
& .\scripts\Repair-CodexAppTools.ps1 -Mode Check
```

| 결과 / Status | 다음 행동 / Next action |
|---|---|
| `Ready` | `LinkPath`는 새로 만들 연결 위치, `TargetPath`는 실제 플러그인 폴더입니다. 두 경로를 확인하고 이 변경을 원할 때만 `Apply`를 실행하세요. Review both paths before applying. |
| `Aligned`, `ExistingJunction` | 설정이 실제 폴더를 가리키거나 올바른 연결이 이미 있습니다. Dot에서 방 조회와 왕복을 확인하세요. Proceed to the Dot test. |
| `RelativeConfig` | 설정이 상대 경로(`.`)를 씁니다. 이 결과만으로 고장이 확인되지는 않습니다. 복구를 건너뛰고 Dot에서 확인하세요. Skip this fix and test from Dot. |
| `Blocked` | JSON의 `Detail`에서 원인을 확인하세요. 기존 폴더나 연결을 지워서 강제로 진행하지 마세요. Read the detail and preserve conflicting entries. |
| `Repaired` | 폴더 연결이 생성됐습니다. `Check`로 다시 확인하고 Dot에서 왕복을 시험하세요. Verify the actual chat reply separately. |
| `Undone`, `NothingToUndo` | 이 스킬이 만든 연결을 제거했거나, 제거할 소유 기록이 없습니다. Rollback finished or no recorded repair was found. |

**복구 / Apply.** `Check`에서 `Ready`를 확인하고 변경을 승인한 경우에만 실행하세요. Run after reviewing the proposed change.

```powershell
& .\scripts\Repair-CodexAppTools.ps1 -Mode Apply
```

**되돌리기 / Undo.** 복구를 취소하려면 스킬 폴더를 지우기 전에 아래 명령을 실행하세요. 연결 옆의 `codex-app-tools.dot-local-thread-repair.json`은 스킬이 만든 연결인지 확인하는 기록이므로 보관하세요. 되돌리기는 기록과 일치하는 연결과 기록 파일만 제거합니다. 실제 플러그인 파일과 채팅은 유지되며, 복구 중 생성된 상위 폴더는 남을 수 있습니다. Keep the receipt. Undo before uninstalling the skill if you want to remove its junction.

```powershell
& .\scripts\Repair-CodexAppTools.ps1 -Mode Undo
```

Codex 업데이트 후 같은 증상이 생기면 `Check`부터 다시 실행하세요. 새 버전은 다른 경로를 사용할 수 있습니다. 문제를 공개 이슈에 올릴 때는 `Status`와 개인정보를 가린 `Detail`이면 시작하기 충분합니다. 출력에 포함된 Windows 사용자 이름이나 개인 폴더 경로는 가려주세요. After updates, check again before applying. Redact personal paths in public reports.

Inspired by [OpenAI Codex issue #61670](https://github.com/openai/codex/issues/61670). Released under the [MIT License](LICENSE).
