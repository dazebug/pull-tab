# rex-pane-placement

- 절차 정본: drive-agent-loop 스킬 — 컴팩션·세션 교체 뒤에는 스킬을 다시 로드하고 이 파일을 다시 읽는다 (규칙의 정본은 요약이 아니다)
- 대상: terminal-checkout · `app` (Core Rex 실행 · HostServer batch · 설정 창 GitHub pane) + 문서
- 시작 커밋: c025f56
- 기준 트리: `/Users/choongjaelee/Codes/terminal-checkout/.claude/worktrees/rex-panes-review` (`worktree-rex-panes-review`) · 작업 트리: `/Users/choongjaelee/Codes/terminal-checkout-rex-panes-work` (`rex-panes-work`)
- 현재: R1 · 마지막 승격 5a8a33f · 리뷰 중 없음 · 게이트 그린 (CoreTests 602 · AppTests 255 · node 427)
- 최근 검증자 판정: 이 구현에 합의한다 — 잔여는 세션 없는 전경의 split 생성 미측정과 전경 활성화 미확정. (드라이버 최종 리뷰, 5a8a33f)

## 배경 — 확인한 원천

- [PR #112](https://github.com/dazebug/terminal-checkout/pull/112) — 로컬 Rex 세션, 전경·배경 탭, Claude 입력 전달을 도입한 시작 커밋 c025f56.
- [PR #80](https://github.com/dazebug/terminal-checkout/pull/80) — cmux 목록 배치에 placement를 도입한 커밋 eb70d54.
- [PR #82](https://github.com/dazebug/terminal-checkout/pull/82) — 배치 전체 거부 시 앱 오류를 보존한 커밋 cee8d0b 및 [배치 결정 기록](../context/batch-fan-out.md).
- [이슈 #69](https://github.com/dazebug/terminal-checkout/issues/69) — cmux 배치의 대상·순서·재시도 실측 출처로 리포에 인용되어 있다.
- [Rex 통합 결정](../context/rex-integration.md) — Remote Control 선검사, 로컬 세션 선택, 생성 재시도와 블록 지정 입력의 근거.
- [cmux 통합 결정](../context/cmux-integration.md) — 균형 배치와 항목 매핑, 응답 기한이 적용되는 부작용 경계.

## 목표

Rex의 목록 실행은 기본으로 새 탭 하나에 항목당 pane 하나를 열고, 탭 배치를 고르면 행마다 새 탭을 연다.

각 명령과 예약된 Claude 입력은 해당 행의 pane에 도달하고 결과도 요청 순서대로 돌아온다.

GitHub 설정에서 두 배치를 선택할 수 있고 미리보기는 실제 목적지를 보여 준다. 전경·배경 선택은 기존 Rex와 같은 효과를 갖는다.

## 완료의 정의

- 반드시 재현해 막아야 끝인 실패: Rex 선택 후 여러 행의 `items[]` 요청 → pane 기본값에도 행 수만큼 탭이 생기며 GitHub 설정에 Rex 배치 선택이 없다.
- acceptance oracle: 드라이버가 빌드한 앱의 headless 서버에 `TERMINAL_CHECKOUT_SOCKET` 과 일회성 인자 `-terminal rex -tabActivation <mode> -rexPlacement.arrangement <pane|tab>` 를 지정하고 framed batch 요청 N=1·3·25를 보낸다. 저장된 설정은 건드리지 않는다. Rex의 `session.view` 와 블록별 `format` 으로 토폴로지와 행별 고유 표식을 대조한다. pane은 새 탭 하나와 N개 블록, tab은 N개 탭과 탭당 블록 하나이며 행별 표식은 자기 블록에만 나타난다. 사용자의 실제 설정(전경)으로 N=3을 한 번 실행해 새 탭과 첫 블록이 표시되는지 확인한다. typed Claude 입력은 배경 pane N=3에서 행별 표식으로 확인한다. 실제 브라우저 버튼 확인은 체크리스트의 수기 항목이다. Core 대역에서 생성 실패, 중간 write 실패, 기한 만료를 주입해 아래 계약과 대조한다.
- 코퍼스 범위: Rex 1.0.1 / API revision 31의 탭과 블록, headless 서버에 보내는 pane·tab framed batch의 N=1·3·25개 항목과 배경 pane N=3의 typed Claude 입력 표식. 26개 요청은 기존 검증에서 거부되므로 25 초과 배치의 탭 가드는 라우팅 단위에서 검증한다.
- 원자성·부분 실패·롤백 경계: 서버 layout 생성은 전부 또는 전무다. 생성 응답이 불확실하면 같은 key로 한 번만 재시도한다. 생성 실패는 전체 항목에 같은 이유를 반환한다. 생성 성공 후 gate 또는 write 실패는 그 항목만 실패하고 다음 항목으로 진행한다. 남은 탭과 pane은 유지하며 write는 재시도하지 않는다.
- 게이트: 리포 루트 `node --test` 및 `node tools/check-locales.js`, 드라이버의 `cd app && swift test`, 위 실기기 oracle. 새 테스트는 먼저 red를 확인하고 구현 후 green을 확인한다. 구현을 되돌리면 실패하거나 여기 이름 붙인 계약을 고정하는 테스트만 남긴다.

## 상정 행위자 — 누가 이 실패를 일으킬 수 있는가

- GitHub 목록 사용자 — 여러 행을 선택하고 Claude 입력이 있는 버튼을 실행하며, 설정에서 터미널·배치·전경 여부를 전환할 수 있다.
- 로컬 Rex 앱·서버·CLI — 여러 로컬 세션, 세션 미연결, Remote Control 거부, 늦은 셸 준비, 생성 응답 유실 및 개별 블록 소멸을 일으킬 수 있다.
- HostServer와 앱 수명주기 — 직렬 큐 대기와 앞 항목 실행으로 응답 예산이 줄고, 종료 중 Claude admission이 거부될 수 있다.

## 비목표 — 건드리지 않는다

- Rex의 이름 있는 탭 재사용, workspace-per-item 및 새 세션 선택 정책.
- 단일 버튼 실행의 배치, cmux placement 동작·저장 키 및 기존 wire 응답 계약 변경.
- 확장 배치 형식, Claude 입력 전달 프로토콜, 다른 터미널의 라우팅 변경.

## 불변 원칙

- `Request.handleRequest` 가 전체 batch를 검증·resolve한 뒤에만 실행기를 호출한다. HostServer는 `execQueue` 안에서 앱 설정을 읽고, 준비한 항목과 admission 및 결과를 요청 인덱스로 대응시킨다.
- HostServer의 그룹 처리를 일반화한 뒤에도 cmux 그룹 경로의 timeline 문구·로그 문구·항목별 결과·admission 해제 순서는 바이트 단위로 같다. cmux를 다루는 기존 테스트(`HostProtocolTests` 의 cmux batch, `CmuxGroupedExecutionTests`, `CmuxPlacementTests`, `CmuxPlacementSetupTests`)는 테스트 파일 수정 없이 통과한다.
- 단일 Rex와 pane 그룹은 `RexLaunch.swift` 의 동일한 `prepareRexWindow` 과 `sendRexCommand` 을 사용한다. 전자는 기존 로컬 클라이언트 선택·전경 실행/폴링·Remote Control 선검사 → `createRexLaunchTarget` → 전경 `session.select` 와 앱 활성화를 묶는다. 생성 후 선택 및 활성화 오류는 기존처럼 로그에 남기고 전송을 진행한다. 배경은 클라이언트와 선택 세션이 필요하며 client action과 앱 실행이 없다.
- 셸 layout에는 명령을 넣지 않는다. 생성은 세션이 있으면 `session.new_window` 한 번, 세션 없는 전경만 `session.create` 의 단일 `initial_windows` 항목을 쓴다. 기존 `RexRPC` 의 stdin JSON, `--autostart=false`, 대상 환경 제거를 그대로 통과한다. 생성 재시도 조건은 기존의 `subprocessFailed`·`replyLost` 두 가지이며 메서드·인수·key를 그대로 재사용한다.
- 다중 pane 응답의 `block_ids` 는 개수 N, 모두 유효하고 서로 다른 ID라는 조건을 첫 write 전에 검사한다. 누락·null·중복·불일치는 전체 실패다. 이때 전 항목이 실패하고, 만들어진 탭은 남으며 오류 문구가 그 사실을 말한다. 보상 삭제는 하지 않는다. 순서 보존을 위해 필터링하거나 정렬하지 않는다. 단일 실행은 `rexNewWindow` 의 첫 ID 및 후속 null 허용 계약을 유지한다. JSON 응답 디코딩은 공유한다.
- 항목마다 `command + claudeSubmitKey` 의 UTF-8 바이트 수로 기존 `awaitShellReading` gate를 적용한다. canonical 버퍼를 초과하는 payload는 raw mode를 확인했을 때만 보낸다. `write` 는 session ID와 block ID를 모두 지정하고 `rexValidateWrite` 로 바이트 수를 확인한다.
- 그룹의 응답 예산은 HostServer 요청 도착부터 단조 시계로 150초다. 그룹 시작과 최초 layout 생성 전, 각 항목 gate 전과 gate 후 write 직전에 기한을 확인한다. 기한이 지난 나머지 항목은 `CommandError.badRequest(batchResponseDeadlineExceededMessage)` 로 실패시키며 추가 write를 시작하지 않는다. 이미 시작한 write의 결과는 그대로 보존한다. 이미 시작한 생성의 같은-key 복구는 같은 논리 연산으로 본다. 기한 뒤 도착한 생성 응답으로 커맨드를 시작하지 않으며, 전경 선택·활성화도 기한을 넘긴 시점에 새로 시작하지 않는다. 이 경계는 Rex 그룹에만 적용하며 기존 개별 탭 경로의 예산 동작은 유지한다.
- 성공한 write마다 `TerminalSessionHandle.rex(sessionID:blockID:cliPath:)` 를 반환한다. 기존 `deliverClaudeInputs` 가 admission당 독립 전달을 실행한다. `RexClaudeIO` 의 process·write·size·format·blob 조회는 블록 주소를 사용하고 `RexScreenReadLog` 와 PID·화면 확인은 전달 단위다. 공유 admission 레지스트리는 토큰과 handle로 추적한다. Claude marker·삭제 확인·본문 반영·CR 순서는 유지한다.

## 배치 점검 (0라운드)

모드: ultrafast

| 점검 | 결과 |
|:--|:--|
| `git check-ignore -q .claude/worktrees/probe` → ignored | ignored (`.git/info/exclude`) |
| 설정 `worktree.baseRef: "head"` 및 에이전트 첫 보고의 HEAD | N/A — 전용 clone 모드. 첫 보고 HEAD c025f56 |
| 에이전트 첫 보고: 작업 트리 경로 · 브랜치 · HEAD | `/Users/choongjaelee/Codes/terminal-checkout-rex-panes-work` · `rex-panes-work` · c025f56 |
| 병렬 구현자 (sol·ultrafast, 독립 갈래가 둘 이상일 때만, 아니면 N/A) — clone · 브랜치 · thread_id · 맡은 항목 · 계획 편집자 | N/A — 직렬, 구현자 하나 (thread 01a28b42-bad5-7f40-9bd0-f793aeb6292d) |
| 리포 오버레이 `.claude/drive-agent-loop.md` — 경로 및 `오버레이 무시: ignored` | 메인 체크아웃의 `.claude/drive-agent-loop.md` 는 git이 추적하는 파일이라 고치지 않는다. 루프 메모는 드라이버 스크래치에 둔다 |
| cmux 패널 (점검 블록 `cmux:` 신호가 켜졌을 때만, 아니면 N/A) — 계획 파일 pane id | N/A |
| 트리마다 의존성 동기화 (기준·작업) | N/A — SwiftPM과 node 표준 라이브러리뿐. Swift 게이트는 드라이버가 clone에서 돌린다 |
| git 밖 로컬 자산을 가리키는 env (이름=절대경로) — 읽기 확인 | 없음 |
| 증분 리뷰 소요(분) — 첫 세 번 | |

## 작업 항목

| # | 항목 | 부류 | 확정 결함 | 파일 집합 | 의존 | 상태 | 근거 | 승격 |
|:--|:--|:--|:--|:--|:--|:--|:--|:--|
| 1 | 동작 변화 없는 추출. `RexLaunch.swift` 에서 단일 실행이 쓰는 준비·생성·전송을 그룹 실행도 부를 수 있는 함수로 뽑는다. 생성 함수는 layout을 인자로 받고 응답의 블록 전부를 돌려줄 수 있어야 한다. 기존 `RexLaunchTests` · `RexControlTests` · `RexClaudeIOTests` 가 테스트 파일 수정 없이 통과해야 한다. 새 테스트는 없다. | Core 리팩터 | (a) 생성 타깃이 첫 블록만 보관 | `app/Sources/Core/Rex{Launch,Control}.swift` | — | agreed | `xcrun swiftc -frontend -parse app/Sources/Core/RexLaunch.swift app/Sources/Core/RexControl.swift` → 종료 0 (구문만) · `git diff --check` → 종료 0 재실행(드라이버): `swift test --package-path app` → 종료 0 · CoreTests 595 (1 skipped — Accessibility가 허용된 환경에서 Warp 탭을 여는 테스트가 스스로 건너뛴다) · AppTests 249 · 실패 0. 테스트 파일 변경 0 (`diff -rq`). | 06556e0 |
| 1b | Rex pane 실행기. arrangement 파싱·25 한도·균형 layout과 `runRexPaneBatch` 를 추가한다. `RexLaunchTests` 의 `Calls` 하나를 여러 블록 주소에 쓸 수 있게 넓혀 재사용한다. N=3·25의 배열 순서, 응답 이상, 선검사 무부작용, 중간 gate/write 실패, gate 도중 만료 및 이미 전송된 항목의 결과 보존을 검증한다. | Core 실행 | (b) 그룹 gate·전송 경로 부재 | `app/Sources/Core/RexPlacement.swift` · `app/Sources/Core/RexLaunch.swift` · `app/Tests/CoreTests/RexLaunchTests.swift` | 1의 공유 함수 | agreed | `xcrun swiftc -frontend -parse app/Sources/Core/RexPlacement.swift app/Sources/Core/RexLaunch.swift app/Tests/CoreTests/RexLaunchTests.swift` → 종료 0 (구문만) · `git diff --check` → 종료 0 · HEAD와 메서드 본문 대조 → 기존 9개 동일, 신규 7개 · 재실행(드라이버): `swift test --package-path app` → 종료 0 · CoreTests 602 (1 skipped) · AppTests 249 · 실패 0. 토글(드라이버, 스크래치 사본 `swift test --filter RexLaunchTests`, 16건 실행): ratio 0.5 → layout 테스트 red · 기본값 tab → 파싱 테스트 red · 블록 역순 대응 → 배경 테스트 red · 중복 ID 허용 → 응답 이상 테스트 red · 항목 격리 제거 → write 실패 테스트 red · 생성 뒤 기한 확인 제거 → 기한 테스트 red(생성 뒤 단언) · gate 뒤 기한 확인 제거 → 기한 테스트 red(gate 뒤 단언) · 선검사 생략 → 전경 테스트 red. 복원 후 16 green. | f0070ab |
| 2 | `runCmuxBatch` 의 준비·admission·timeline·결과 소비를 `runGroupedBatch` 로 옮긴다. 터미널별 어댑터는 prepared items, activation, 동일 deadline closure를 받아 순서 있는 handle 결과와 timeline·log 문구를 반환한다. Rex 문구에 cmux라는 낱말이 없어야 한다. 결과 개수가 다르면 admission 전부를 해제한 뒤 기존 `Request.handleRequest` 의 개수 불일치 처리를 유지한다. Rex 그룹 경로 선택은 `handleRequest` 호출 전에 큐 안에서 읽은 `rexPlacement.arrangement` 와 요청의 원시 `items` 배열 길이로 정한다. 터미널이 Rex이고 `items` 가 배열이며 arrangement가 pane이고 길이가 pane 한도 이하일 때만 `runBatch` 를 준다. tab 선택과 한도 초과는 `runBatch = nil` 로 기존 per-item 경로를 탄다. 그룹 클로저 안에서 per-item 실행을 재구현하지 않는다. 별도 Rex framed 요청 테스트에서 기본 pane, tab/단일 우회, mixed 결과 및 admission을 검증한다. | Host 배치 접속 | (a) Rex batch 훅 부재 (b) 그룹 준비·완료 처리의 cmux 전용 결합 (c) 그룹 처리의 timeline·log 문구가 cmux 고정 | `app/Sources/App/{HostServer,Settings}.swift` · `app/Tests/AppTests/RexBatchProtocolTests.swift` · `app/Tests/AppTests/HostProtocolTests.swift` | 1·1b의 실행기·파싱·한도 계약 | agreed | `xcrun swiftc -frontend -parse app/Sources/App/HostServer.swift app/Sources/App/Settings.swift app/Tests/AppTests/HostProtocolTests.swift app/Tests/AppTests/RexBatchProtocolTests.swift` → 종료 0 (구문만) · `node --test tests/source-audit.test.js` → 2 통과 · `git diff --check` → 종료 0 · 재실행(드라이버): `swift test --package-path app` → 종료 0 · CoreTests 602 (1 skipped) · AppTests 252 · 실패 0. 토글(드라이버, 스크래치 사본 `swift test --filter 'RexBatchProtocolTests\|HostProtocolTests'`): Rex 그룹 경로를 끄면 `RexBatchProtocolTests` 3건 red. 단일 요청 테스트는 경로를 꺼도 통과해 삭제했다. | 62483c9 |
| 3 | GitHub 설정에서 기존 arrangement 컨트롤의 선택지와 저장 액션을 표시 중인 터미널에 맞춘다. Rex는 두 세그먼트와 identity/name/hint 숨김, cmux는 기존 세 세그먼트와 draft 보존. `SetupWindowPresentation` 은 Rex pane과 일반 행별 탭 목적지를 모델링한다. Rex pane 그림은 새 탭 하나 아래 같은 순서의 세 pane을 균형 분할하고 cmux sidebar를 그리지 않는다. tab 그림은 기존 행별 탭을 쓴다. `app.setup.github.batch.arrangement` · `app.setup.github.arrangement.{pane,tab}` · `app.setup.preview.general.newTab` · `app.setup.github.effect.nonCmux` 를 재사용하고 `app.setup.github.effect.rex.pane` 한 문장만 5개 앱 로케일에 추가한다. 화면 캡션과 접근성 설명이 같은 resolver를 쓴다. `Localization.swift` 의 기존 조회와 오류 번역 경로를 재사용한다. 설정 전환·즉시 저장·키 격리·목적지를 기존 AppKit 테스트 경계에서 검증한다. | 설정·미리보기 | (a) Rex 배치 선택 부재 (b) Rex 미리보기가 행별 탭에 고정 | `app/Sources/App/SetupWindow{GitHubPane,Presentation,PreviewView,Controller}.swift` · `app/Sources/App/SetupWindowSlackPane.swift` · `app/Sources/App/Resources/*.lproj/Localizable.strings` · `app/Tests/AppTests/{SetupWindowGitHubPaneTests,SetupWindowPresentationTests}.swift` | 1·1b의 arrangement 계약, 2의 저장 접근자 | agreed | `node --test` → 427 통과 · `node tools/check-locales.js` → 5개 카탈로그 일치 · `plutil -lint app/Sources/App/Resources/*.lproj/Localizable.strings` → 5개 OK · `xcrun swiftc -frontend -parse` (변경 Swift 6개) → 종료 0 · `git diff --check` → 종료 0 · 재실행(드라이버): `swift test --package-path app` → 종료 0 · CoreTests 602 (1 skipped) · AppTests 255 · 실패 0 · `node --test` 427 통과 · `node tools/check-locales.js` 종료 0. 토글(드라이버, 스크래치 사본 `swift test --filter 'SetupWindowGitHubPaneTests\|SetupWindowPresentationTests\|CmuxPlacementSetupTests'`, 45건 실행): pane의 Rex 분기 끄기 → 두 칸 테스트 red · controller의 Rex 저장 분기 끄기 → 저장 격리 테스트 red · presentation의 pane 판정 뒤집기 → 미리보기 테스트 red · cmux 테스트는 그대로 통과. 렌더(드라이버, 화면 밖 PNG): Rex pane — 칸 둘, identity 행 없음, 탭 줄(현재 탭 + 새 탭), 왼쪽 위 1·왼쪽 아래 2·오른쪽 3 · Rex tab — 탭 1·2·3 · cmux pane — 칸 셋과 identity 행 그대로. | 002e827 |
| 4 | README 네 언어에 기본 pane과 tab 선택을 설명한다. Rex 결정 기록에는 실측된 DFS 순서·비율·같은-key 재현과 미측정 범위를 남긴다. 체크리스트의 기존 Rex 탭 전용 batch 항목을 pane·tab·전경·배경·Claude 표식 oracle로 갱신하고, 실제 브라우저 버튼과 세션 없는 전경의 `session.create` split 및 같은 key 재생을 수기 항목으로 둔다. `CLAUDE.md` 에는 코드만으로 확인하기 어려운 블록 순서 계약과 키 재생 실측 함정만 남긴다. | 사용자 문서·검증 기록 | — | `README.md` · `README.ko.md` · `README.ja.md` · `README.zh-Hant.md` · `docs/context/rex-integration.md` · `docs/context/index.md` · `docs/new-terminal-checklist.md` · `CLAUDE.md` | 1·1b·2·3의 실제 동작 및 드라이버 실측 | agreed | `node --test` → 427 통과 · `node tools/check-locales.js` → 종료 0, 5개 카탈로그 일치 · `git diff --numstat -- README*.md` → 각 1줄 교체 · `git diff --check` → 종료 0 · 대조(드라이버): 문서 diff를 실측 기록과 한 줄씩 대조 · README 번역본의 인용 표기를 카탈로그 값과 대조해 탭·タブ·分頁 로 정정. | 5a8a33f |

## 결정 원장

| # | 유형 | 주장/위험 | 결정 | 근거 (명령·수치·경로 · SHA 또는 리뷰 번호) | 잔여 불확실성 |
|:--|:--|:--|:--|:--|:--|
| D1 | 사용자 | 2026-12-19 | "Rex도 pane을 cmux처럼 나눌 수 있잖아 그게 반영 안 된 거 같은데" — 목록 실행을 Rex에서도 pane으로 나눈다. | 사용자 발언 | |
| D2 | 드라이버 | arrangement 범위와 기본값 | 범위는 arrangement 두 가지 — **pane(탭 하나를 N pane으로)** 과 **tab(지금처럼 행마다 탭 하나)**. 기본값은 pane이다 (cmux 기본과 같다. 사용자의 저장값은 `cmuxPlacement.arrangement = pane`, identity 미설정 = always-new, 선택된 터미널 rex, tabActivation foreground). | R0 배정 | |
| D3 | 드라이버 | 설정 키 | Rex 설정은 cmux와 **별도 키** `rexPlacement.arrangement` ("pane" \| "tab", 그 밖·미설정은 pane)에 둔다. cmux의 `workspace-per-item` 과 identity(Find by name)는 Rex에 대응물이 없거나 이번 범위가 아니어서, 키를 공유하면 숨은 매핑이 생긴다. cmux의 저장 키·동작은 바꾸지 않는다. | R0 배정 | |
| D4 | 드라이버 | 범위 밖 | 비목표 — Rex의 이름 있는 탭 재사용(Find by name 대응), workspace-per-item 대응, 단일 버튼 실행의 배치, cmux placement 동작·저장 키 변경, 탭이 들어갈 세션 선택 규칙 변경. | R0 배정 | |
| D5 | 드라이버 | pane 한도 | pane 한도는 cmux와 같은 25 (실측: 25 pane 생성 성공). batch 한도(`batchItemLimit`)가 25라 지금은 닿지 않지만, 한도를 넘는 N은 tab 경로로 보내는 가드를 cmux와 같은 이유로 둔다. | R0 실측 N=25, 1312 ms | 서버 conflict 한계 미측정 |
| D6 | 드라이버 | 균형과 순서 | 레이아웃은 균형 이진 분할(first = ceil(n/2), 깊이 0은 horizontal, 깊이마다 방향 교대)에 `ratio = first/n` — 실측에서 모든 pane 면적이 같았다. `block_ids` 는 layout의 before→after 깊이 우선 순서이고 이것이 항목 순서다. | R0 실측 N=3·25, N=25 각 면적 0.04 | 전경 표시 후 pane 크기·첫 블록 포커스는 종결 전 실기기 종단에서 드라이버가 N=3 전경으로 잰다 |
| D7 | 드라이버 | 생성 뒤 응답 이상 시 남는 탭 | 닫지 않는다 — 믿을 수 없는 응답의 window ID로 파괴 호출을 하지 않는다 | R0 설계 리뷰 | 빈 pane이 든 탭이 남을 수 있다 |
| D8 | 드라이버 | 생성 호출 중 응답 기한 만료 | 같은 key 복구 한 번은 허용하고, 그 뒤 선택·활성화·write는 시작하지 않으며 미전송 항목은 기한 실패로 돌려준다 | R0 설계 리뷰 — cmux 그룹 실행의 기한 계약(`CmuxGroupedExecution.swift` 의 send 직전 재확인)과 같은 방향 | 명령이 없는 pane이 든 탭이 남을 수 있다 |
| D9 | 드라이버 | 세션 없는 전경에서 `session.create` 의 split layout과 같은 key 재생 | 미측정으로 둔다 — 이 기기에서 그 상태를 만들려면 사용자의 Rex 창을 전부 닫아야 한다. 같은 layout JSON과 같은 응답 파서를 쓰고, 체크리스트의 실기기 항목으로 남긴다 | `rex api describe session.create` 의 `initial_windows[].layout` 과 출력 스키마 | 미측정 |
| D10 | 드라이버 | 그룹 전달 시작의 주입점(HostServer 생성자의 전달 closure) | 수용 — 성공 항목의 입력과 handle 대응을 framed 요청 경계에서 고정할 다른 수단이 없다(실제 전달은 터미널이 있어야 돈다) | R1 리뷰 3 · `RexBatchProtocolTests` 의 mixed 결과 테스트 | per-item 경로는 주입점 없이 직접 호출한다 |
| D11 | 드라이버 | 전경 표시 후 pane 크기·첫 블록 포커스 | 측정 완료 — 표시된 뒤 크기는 분할을 따르고(203×44 · 203×44 · 100×91) 첫 블록에 포커스가 간다 | 실기기 08:05, `{cd}` 프리셋 N=3 전경 | 전경 실행 뒤 Rex가 맨 앞에 오는지는 미확정 |
| D12 | 드라이버 | 테스트 심사 | 유지 15개 · 삭제 0개. 신규 13개는 토글에서 실패했고 기존 2개는 이름 붙인 호환 계약을 고정한다. | `git diff c025f56..HEAD -- app/Tests` 클래스별 심사 | — |

## 전수 소탕 표

| 대상 | 판정 | 코드로 알 수 없는 이유 또는 `파일:행` |
|:--|:--|:--|
| Rex 단일 실행과 생성 파서의 호출부 | 기존 호출 계약 유지 | `app/Sources/Core/TerminalRunner.swift:365` · `app/Tests/CoreTests/RexLaunchTests.swift:63` · `app/Tests/CoreTests/RexControlTests.swift:195` |
| Rex 기존 세션 → layout, 전경 세션 없음 → initial layout | 항목 1·1b | `app/Sources/Core/RexLaunch.swift:171` |
| Rex layout 순서 → gate → write → handle | 항목 1·1b | 드라이버가 `session.view` 에서 N=3·25 DFS 순서를 응답과 대조했다. |
| `runRexPaneBatch` 의 항목과 블록 매핑 | 전체 ID 검증 후 응답 순서로 대응 | `app/Sources/Core/RexPlacement.swift:79` · 개수·유효성·유일성 확인이 끝난 뒤에만 명령과 블록을 같은 인덱스로 묶는다. |
| 그룹 시작 및 `prepareRexWindow` 의 최초 앱 실행 | 기한 확인 | `app/Sources/Core/RexPlacement.swift:69` · `app/Sources/Core/RexLaunch.swift:142` |
| `prepareRexWindow` 의 `session.new_window` 또는 `session.create` | 최초 호출 직전 기한 확인, 같은 key 복구 1회는 예외 | `app/Sources/Core/RexLaunch.swift:180` |
| `prepareRexWindow` 의 `session.select` 및 전경 앱 활성화 | 생성 후 선택 전 및 선택 후 활성화 전 각각 기한 확인 | `app/Sources/Core/RexLaunch.swift:66` · `app/Sources/Core/RexLaunch.swift:76` |
| `sendRexCommand` 의 항목별 `write` | gate 전 및 gate 반환 후 write 전 기한 확인 | `app/Sources/Core/RexLaunch.swift:92` · `app/Sources/Core/RexLaunch.swift:113` |
| HostServer의 cmux 그룹·Rex pane 그룹·Rex tab 및 한도 fallback | 항목 2 | `app/Sources/App/HostServer.swift:262` |
| HostServer 그룹 처리의 터미널별 문구와 admission 출구 | 문구는 Rex 선택 클로저와 cmux 어댑터에만 있다. 공통 흐름은 admission 거부와 결과 개수 불일치에서 확보분 전부를 해제하고, 정상 개수에서 실패 항목은 즉시 해제, 입력 있는 성공 항목은 전달로 이관, 입력 없는 성공 항목은 해제할 admission이 없다. | `app/Sources/App/HostServer.swift:270` · `app/Sources/App/HostServer.swift:446` · `app/Sources/App/HostServer.swift:509` · `app/Sources/App/HostServer.swift:529` · `app/Sources/App/HostServer.swift:546` |
| 단일 실행과 다른 터미널 | 기존 경로 유지 | `app/Sources/Core/TerminalRunner.swift:365` |
| Claude argv·typed, tty와 화면·blob의 블록 주소, 전달별 상태 | 기존 경로 재사용 | `app/Sources/Core/ClaudeInjector.swift:1167` · `app/Sources/Core/RexClaudeIO.swift:3` |
| GitHub 배치 UI·이름·문장 | Rex는 2칸과 공통 예시 제목. pane 문장만 별도이고 tab은 기존 행별 탭 문장. cmux 이름 동작은 그대로. | `app/Sources/App/SetupWindowGitHubPane.swift:23` · `app/Sources/App/SetupWindowGitHubPane.swift:378` · `app/Sources/App/SetupWindowGitHubPane.swift:422` |
| GitHub 미리보기의 .cmux 목적지와 이름 있는 workspace | Rex pane은 탭 밑에 3분할, Rex tab은 기존 행별 탭. cmux sidebar·이름 경로는 그대로. | `app/Sources/App/SetupWindowPresentation.swift:531` · `app/Sources/App/SetupWindowPreviewView.swift:389` · `app/Sources/App/SetupWindowPreviewView.swift:426` |
| arrangement 저장·identity·이름 액션 | Rex arrangement만 Rex 키로 분기. cmux 저장 및 cmux 전용 identity·이름 액션은 그대로. | `app/Sources/App/SetupWindowController.swift:1299` · `app/Sources/App/SetupWindowController.swift:1315` |
| 설치·권한 문제, 소켓 상태 및 General 연결 상태 | 그대로. Rex는 기존 Rex 상태와 권한 분기. | `app/Sources/App/SetupWindowPresentation.swift:410` · `app/Sources/App/SetupWindowPresentation.swift:464` · `app/Sources/App/SetupWindowController.swift:622` · `app/Sources/App/SetupWindowController.swift:747` · `app/Sources/App/SetupWindowController.swift:787` |
| General·Slack 미리보기 목적지와 그림 | 그대로. Rex는 두 곳 모두 새 탭. | `app/Sources/App/SetupWindowPresentation.swift:512` · `app/Sources/App/SetupWindowPresentation.swift:578` · `app/Sources/App/SetupWindowPreviewView.swift:158` · `app/Sources/App/SetupWindowPreviewView.swift:271` · `app/Sources/App/SetupWindowPreviewView.swift:286` · `app/Sources/App/SetupWindowPreviewView.swift:318` |
| README 네 언어의 GitHub 설정과 목록 사용법 | 설정 줄에 기본 split·tab 선택·25행 한도를 추가했다. 사용법의 기존 행별 세션 설명은 pane 안의 실행에도 맞는다. | `README.md:64` · `README.ko.md:65` · `README.ja.md:65` · `README.zh-Hant.md:65` |
| 새 터미널 체크리스트의 비-cmux 미리보기와 Rex batch | 일괄 행별 탭 설명을 제거하고 pane·tab·실기기 항목으로 갱신했다. | `docs/new-terminal-checklist.md:50` · `docs/new-terminal-checklist.md:252` |
| Rex 결정 기록·색인·개발 불릿 | split 토폴로지와 블록 대응의 실측 근거를 추가했다. | `docs/context/rex-integration.md:43` · `docs/context/index.md:6` · `CLAUDE.md:67` |
| 배치 envelope, cmux 배치, Rex 전경·배경과 단일 탭 설명 | Rex 목록 토폴로지를 단정하는 추가 문장 없음. | `docs/context/batch-fan-out.md:3` · `docs/context/cmux-integration.md:89` · `docs/context/tab-activation.md:13` |

## 라운드 로그

### R0

#### 설계 리뷰 — 77436bd · 승격 07:30 · 리뷰 07:26∼07:29 · 왕복 1

- 반박: (1) 항목 1이 출하 경로 리팩터와 새 실행기를 한 승격에 섞는다 (2) Rex 그룹 경로의 선택 시점이 불명확해 per-item 실행을 복제할 위험 (3) acceptance oracle이 드라이버가 실행할 수 없는 브라우저 버튼에 기댄다 (4) cmux 무변경이 불변 원칙에 없다 (5) 그룹 처리의 timeline·log 문구가 cmux 고정 (6) 생성 뒤 응답 이상 시 남는 탭의 처리 미정
- 처리: (1) 항목 1을 1·1b로 분할 (2) 라우팅을 `handleRequest` 호출 전 결정으로 명시 (3) oracle을 headless 서버 framed 요청으로 교체 (4) 불변 원칙 추가 (5) 항목 2 확정 결함 (c) 추가 (6) 닫지 않는다 — 원장 행 D7
- 실측: `node --test` 427 통과, 실패 0 · `node tools/check-locales.js` 종료 0, 다섯 카탈로그 일치. `swift build --build-tests --package-path /Users/choongjaelee/Codes/terminal-checkout-rex-panes-work/app` 종료 1, 사용자 모듈 캐시 출력 경로에서 `Operation not permitted` · 원문 `.git/rex-pane-swift-build.log`.
- 판정: "이 계획으로 시작하는 데 합의한다 — 위 6건 반영 조건." (드라이버)

### R1

#### 리뷰 1 — 증분 · 06556e0 · 승격 07:35 · 리뷰 07:32∼07:35 · 왕복 1

- 차단: 없음 (리팩터 — 확정 결함 (a) 생성 타깃이 첫 블록만 보관)
- 수정: 항목 1, `prepareRexWindow` · `sendRexCommand` · `rexCreatedWindow` 추출 (배정 07:31 · 완료 07:31)
- 실측: `swift test --package-path app` 종료 0 · CoreTests 595 (1 skipped) · AppTests 249 · 테스트 파일 변경 0
- 판정: "항목 1 확인 — 추출만이고 호출 순서·인자·오류 문구가 같다(기존 Rex 테스트 무수정 통과). 새 표면 `RexCreatedWindow.blockIDs` 는 아직 소비자가 없어 다음 항목에서 검증한다." → 항목 1 `cleared`

#### 리뷰 2 — 증분 · 06556e0..f0070ab · 승격 07:43 · 리뷰 07:37∼07:42 · 왕복 2

- 차단: gate 뒤 기한 확인이 gate 결과보다 먼저여서 gate 스스로의 거절 이유가 기한 문구에 가려진다 · 생성 뒤 기한 확인이 두 곳에 중복
- 수정: 항목 1b, 기한 확인을 write 직전으로 이동 · 중복 한 곳 제거 (배정 07:35 · 완료 07:36 · 수정 07:42)
- 실측: `swift test --package-path app` 종료 0 · CoreTests 602 (1 skipped) · AppTests 249 · 새 테스트 7개 토글 red 확인(스크래치 사본)
- 판정: "항목 1b 확인 — 블록 대응·응답 검증·항목 격리·기한 경계가 진입점 테스트로 막혀 있고, 단일 실행의 기본 인자 경로는 그대로다. 빈 목록·한도 초과는 실행기에서 닫힌다." → 항목 1b `cleared`

#### 리뷰 3 — 증분 · f0070ab..62483c9 · 승격 07:50 · 리뷰 07:44∼07:50 · 왕복 3

- 차단: 새 테스트 파일의 컴파일 오류(비던짐 클로저 안의 던지는 호출) · 단일 요청 테스트가 변경을 되돌려도 통과
- 수정: 항목 2, 테스트 클로저 수정 · 단일 요청 테스트 삭제 (배정 07:43 · 완료 07:44 · 수정 07:46·07:48)
- 실측: `swift test --package-path app` 종료 0 · CoreTests 602 (1 skipped) · AppTests 252 · Rex 경로를 끄는 토글에서 새 테스트 3건 red · 실기기(빌드한 앱의 headless 서버, 배경, Rex 1.0.1): pane N=3 → 탭 1·블록 3·행별 표식이 자기 블록에만(0.9 s) · tab N=2 → 탭 2·탭당 블록 1 · pane N=1 → 탭 1·블록 1 · pane N=25 → 탭 1·블록 25·표식 순서 일치(3.8 s)
- 판정: "항목 2 확인 — 경로 선택이 요청 처리 전에 한 곳에서 정해지고 그룹 처리는 한 함수다. cmux의 문구·순서·결과는 그대로이고, 기존 테스트는 행별 실행 테스트 1건만 tab 전제로 바뀌었다." → 항목 2 `cleared`

#### 리뷰 4 — 증분 · 62483c9..002e827 · 승격 07:59 · 리뷰 07:53∼07:59 · 왕복 4

- 차단: 테스트 컴파일 오류(`StaticString` 자리의 `String`) · 문장 모델의 플래그가 case 이름과 어긋남
- 수정: 항목 3, 테스트 수정 · Rex pane 문장을 자기 case로 분리 (배정 07:52 · 완료 07:53 · 수정 07:55·07:57)
- 실측: `swift test --package-path app` 종료 0 · CoreTests 602 (1 skipped) · AppTests 255 · `node --test` 427 · 새 테스트 3개 토글 red · 화면 밖 렌더로 Rex pane·Rex tab·cmux pane 확인
- 판정: "항목 3 확인 — Rex에서만 두 칸이 보이고 저장이 Rex 키로 격리된다. cmux의 화면·저장·테스트는 그대로다." → 항목 3 `cleared`

#### 실기기 — 002e827 빌드의 headless 서버 · 08:02∼08:06 · Rex 1.0.1 / API revision 31

- 차단: 없음
- 수정: 없음
- 실측: 배경, 실제 이슈 목록 프리셋(`{cd} && claude` + `!gh issue view {number} --comments`) N=3을 두 번 → 탭 1·pane 3, 앱 로그 "delivery finished — sent 1 of 1 input(s)" ×3, 각 pane 화면에 자기 행의 입력만 · 전경, `{cd}` 프리셋 N=3 → 새 탭이 세션의 활성 탭이 되고 첫 pane에 포커스, pane 크기 203×44 · 203×44 · 100×91(2/3 | 1/3 분할과 일치), 각 pane이 리포 폴더로 이동. 실행 직후 맨 앞 앱은 Rex가 아니었다 — macOS가 활성화를 받아들이지 않았는지 사용자가 다른 앱으로 돌아갔는지는 가리지 못했다
- 판정: "실기기에서 pane 배치·tab 배치·typed 입력·전경 표시가 계약대로다. 전경 실행 뒤 Rex가 맨 앞에 오는지는 이번 실행으로 확정하지 못했다(단일 탭 실행과 같은 경로)."

#### 리뷰 5 — 최종 · c025f56..5a8a33f · 승격 08:10 · 리뷰 08:10∼08:12 · 왕복 1

- 차단: 없음
- 수정: 항목 4, README 번역본의 인용 표기를 카탈로그와 맞춤 (배정 08:06 · 완료 08:07 · 수정 08:09)
- 실측: `swift test --package-path app` 종료 0 · CoreTests 602 (1 skipped) · AppTests 255 · `node --test` 427 · `node tools/check-locales.js` 종료 0 · 실기기는 리뷰 3과 실기기 소절의 실측
- 판정: "이 구현에 합의한다 — 목록 실행을 Rex 탭 하나의 pane으로 나누는 원 요구가 실행·설정·문서에서 닫혔고 cmux 경로는 그대로다. 잔여: 세션 없는 전경의 split 생성 미측정, 전경 실행 뒤 Rex가 맨 앞에 오는지 미확정." (드라이버) → 항목 1 · 1b · 2 · 3 · 4 `agreed`

## 열린 질문

없음.
