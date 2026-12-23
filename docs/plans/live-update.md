# live-update

- 절차 정본 · drive-agent-loop의 plan-template.md
- 대상 · Pull Tab의 설치 스크립트, macOS 앱, Chrome 확장
- 시작 커밋 · 7386ae5bd58b9eb7ad7734c6c60345a8736dc379
- 기준 트리 · 현재 clone의 7386ae5, 확장 선행 트리 ../pull-tab-options-panel-work 의 options-panel-work 0bd537e, 앱 선행 트리 ../pull-tab-settings-panes 의 settings-panes cc7b9c4
- 작업 트리 · /Users/choongjaelee/Codes/pull-tab-live-update-work (live-update-work)
- 현재 · R0 초안 · 리뷰 없음 · 게이트 미실행
- 최근 검증자 판정 · 미요청

## 배경 — 확인한 원천

- [화면 개편 계획](../../../terminal-checkout-mockups/ui-refactor/plan.md) 의 7번이 종료 대기와 열린 탭 교체를 정한다. 8번은 첫 명령과 연결 증거를 분리하고, 10번은 편집과 실행의 유실 방지를 자동 새로고침의 전제로 둔다.
- [Updating](../../README.md#updating) 에는 현재 수동 설치와 탭별 새로고침이 적혀 있다.
- [프로젝트 규약](../../CLAUDE.md) · [결정 색인](../context/index.md) · [실패 계약](../context/actionable-failures.md) · [테스트 관례](../context/testing.md) · [제품 이름](../context/product-name.md). 기존 호스트 이름과 식별자, 확인된 미전송과 결과 미확인의 구분을 유지한다.

## 목표

The installer stages the replacement, waits for accepted work and its replies, then swaps and opens the app. An expired pre-swap wait leaves the installed bundle in place.
The app reports a stale loaded extension and clears the warning when Chrome reports the bundled version.
One extension reload replaces buttons in open GitHub tabs without navigation, retaining open drafts and visible uncertainty about execution.

## 완료의 정의

- 재현할 실패 · 목록 8건, 응답 쓰기, Slack, 터미널 테스트, Claude 전달 중 설치로 작업이 끊김. 교체 사이 옛 앱이 다시 뜸. ↻ 뒤 열린 탭의 버튼 중복, 초안 소실, 결과 미확인 소실 또는 실행 중복.
- Acceptance oracle · 가짜 프로세스와 임시 설치 경로에서 실제 셸 함수 실행. 신호 후 admission 거절, 기존 응답과 자식 전달 종료 후 exit, 상한·rename 실패 시 원본 보존 확인. 해시 동일/변경, hello의 큐·안내 독립성, 아래 조건표 전부, manifest 목록 일치, 두 번 넘겨받기, 유효 컨텍스트에 가짜 이벤트, 초안·결과 이월을 red → green으로 고정한다.
- 코퍼스 · 선행 확장 manifest의 content_scripts 1개, CSS 1개, JS 4개. 목록 실행 8건과 활성/잠든 탭을 섞은 30탭. 앱 5개 locale과 README 4개. 실제 측정은 아래 순서로 드라이버가 한다.
- 검사 · 가짜 프로세스와 임시 INSTALL_DIR로 실제 셸 함수를 실행한다. 첫·두 번째 종료, 300초 상한, rename 롤백, open 재시도와 수동 열기, 제거 신호를 검사한다. headless e2e에서 프레임 처리·쓰기·Claude 전달 중 SIGTERM, 새 요청의 거절, 자식 exec 뒤 SIGTERM 기본 동작을 검사한다. Slack과 터미널 테스트의 거절 표시 및 언어 재시작의 공통 판정을 검사한다.
- 검사 · 해시 동일/변경, hello의 기록·큐·첫 설치 안내 독립성, 실행의 unknown/레거시 구분, 주의 조건표 전체. manifest 목록, 잠든 탭, 탭 단위 실패, 두 번 넘겨받기, 유효 컨텍스트의 가짜 신호, 초안·미확인 이월, 뒤늦은 답 무시, 재전송 0건을 고정한다.

| 순서 | 드라이버 실측 | 관찰 |
|---|---|---|
| 1 | 옛/새 앱에서 목록 8건·응답·Claude 전달 중 설치하고 두 rename 전후 클릭 | 두 종료, 응답과 전달, PID, 명령 수, 상한, LaunchServices 지연과 open 재시도 |
| 2 | 앱만 변경/확장 변경, 첫 설치·개발용·두 프로필·Chrome 재시작, Chrome 111과 최신의 ↻ | 버전, 시각, 주의 및 해제, onInstalled reason |
| 3 | 활성·잠든·얼어 있는 30탭, 이동과 함께 ↻ 두 번, 5350bfc에서도 비교 | 5350bfc · 새 버전 → 새 버전: 한 벌, 클릭당 한 건, 초안과 미확인 보존. 30탭(얼린 탭 1, 잠든 탭 2) 한 벌. 새로고침하는 순간 이동 중이던 탭은 카드에 중복 선언 오류가 남고 버튼은 한 벌. |
| 4 | manifest CSS와 재주입 CSS로 ↻·SPA 이동·일반 탐색 | 구형 CSS 잔류와 cascade. 시트 제거·이름 공간 변경은 범위 밖 |
| 5 | 앱 5개 언어와 README 4개 | 줄바꿈, 키보드·화면 읽기, 기존 문제와 동시 표시 |

임시 코드의 기존 실측은 삽입 392 ms, hello 550 ms, 두 번 ↻ 뒤 버튼 한 벌과 클릭당 요청 하나다.

## 상정 행위자 — 누가 이 실패를 일으킬 수 있는가

- 목록 실행·Slack·터미널 테스트·Claude 전달 중 설치하는 사용자, 교체 구간에 클릭하는 사용자, 응답 또는 메모를 기다리며 ↻를 누르는 사용자.
- Chrome 재시작 사용자, 잠든 탭을 포함한 30탭 사용자, 저장소 폴더를 직접 로드하는 개발자, 두 Chrome 프로필 사용자.
- 오래된 앱을 다시 여는 relay, 앱 응답 전에 끊기는 Chrome 연결, 가짜 DOM 이벤트를 보낼 수 있는 GitHub 페이지.

## 비목표 — 건드리지 않는다

- Automatic extension reload, Web Store distribution, first-install redesign, Notification Center, signing or notarization changes.

## 불변 원칙

- Keep the relay byte-for-byte unchanged. Preserve request semantics and never replay a request. Keep Chrome 111, existing permissions, source manifest, failure fixture and the extension settings schema. Worker never writes settings.
- SIGTERM alone initiates drain. Keep ordinary Quit, logout and shutdown paths. Keep uninstall immediate. Use KILL for the app and leave the helper signal unchanged.
- 구현·커밋·게이트는 초안 승인 이후. 파일·커밋·코드 주석은 영어, 문단은 한 논리 줄. 전용 clone 밖은 읽기만 하고 미커밋 스크래치는 .git/ 에 둔다. 테스트에서 창을 표시하지 않는다. 게이트는 종료 코드와 실행 건수를 보고하고 환경 오류는 원문을 남긴다.

## 배치 점검 (0라운드)

모드: ultrafast

| 점검 | 결과 |
|:--|:--|
| worktree ignore · baseRef · overlay · cmux · 의존성 · env · 리뷰 시간 | 드라이버 미측정 |
| 에이전트 첫 보고 | /Users/choongjaelee/Codes/pull-tab-live-update-work · live-update-work · 4bf577d docs: plan for updates that finish running work and reach open tabs · 7386ae5 feat: the settings window leads with what you choose and what to do next, and keeps diagnostics in Help (#121) |
| 병렬 구현자 | N/A. 초안은 직접 작성 |

## 작업 항목

| # | 항목 | 부류 | 확정 결함 | 파일 집합 | 의존 | 상태 | 근거 | 승격 |
|:--|:--|:--|:--|:--|:--|:--|:--|:--|
| 1 | Drain accepted work and stage the installer swap | Lifecycle | (a) immediate termination (b) cold-start race | install.sh · uninstall.sh · tools/install-app.sh · tests/install-swap.test.js · app/Sources/App/{main,AppDelegate,HostServer,Settings,SetupWindowController}.swift · app/Sources/Core/ClaudeInjector.swift · app/Tests/ · app/e2e.sh | main에 합쳐진 앱·실패/설정 요청 계약 | (a) claimed, (b) claimed | `bash .git/build-drain.sh` → exit 0, Build complete. `xcrun xctest -XCTest AppTests.WorkDrainTests .git/tc-swift-build/out/Products/Debug/AppTests.xctest` → exit 0, 4 tests. `xcrun xctest -XCTest AppTests.LocaleRestartTests .git/tc-swift-build/out/Products/Debug/AppTests.xctest` → exit 1, 11 tests, the fixture helper could not bind. `xcrun xctest -XCTest AppTests.HostProtocolTests .git/tc-swift-build/out/Products/Debug/AppTests.xctest` → exit 1, 22 tests, creating the socket failed: Operation not permitted. `node --test` → exit 0, 530 tests passed. `node --test tests/install-swap.test.js` → exit 0, 9 tests passed. | |
| 2 | Build the extension identity, receive hello and render the warning | Compatibility | — | app/{build,verify-bundle,e2e}.sh · app/Sources/App/{Installer,HostServer,Settings,SetupWindowPresentation,SetupWindowSharedPanel,SetupWindowController}.swift · app/Sources/App/Resources/*.lproj/Localizable.strings · extension/background.js · app/Tests/ · tests/worker-*.js | 1의 HostServer admission/응답 계약 | claimed | `node --test` → 0, 602 tests. `node tools/check-locales.js` → 0, 5 catalogues. `bash .git/build-drain.sh` → 0, 0 tests. `xcrun xctest -XCTest AppTests.ExtensionVersionEvidenceTests <bundle>` → 0, 2 tests. `xcrun xctest -XCTest AppTests.SetupWindowSharedPanelTests/testExtensionWarningLaysOutWithOnePrimaryActionInAllLocales <bundle>` → 0, 1 test. `xcrun xctest -XCTest AppTests.SettingsRequestTests/testHelloBypassesExecutionAndPreservesRequestEvidence <bundle>` → 1, 1 test. `xcrun xctest -XCTest AppTests.HostProtocolTests/testServeUsesHandleRequestOutputAndRecordsContact <bundle>` → 1, 1 test. | |
| 3 | Reinject open tabs and transfer draft and uncertainty | Content lifecycle | (a) stale UI (b) duplicate injection (c) state loss | extension/{background,content,layout,defaults,i18n}.js · extension/page.css · tests/{worker-*,failure-notice.test,buttons.test}.js | 2의 onInstalled 진입점, 3∼5번 선행 확장 | verified | | |
| 4 | Describe the update and record decisions | Documentation | — | install.sh · README.md · README.ko.md · README.ja.md · README.zh-Hant.md · CLAUDE.md · docs/context/ | 1∼3의 확정 동작 및 실측 | claimed | `node --test` → exit 0, 609 tests. `node tools/check-locales.js` → exit 0, 5 catalogues. `git diff --check` → exit 0. `wc -l README*.md` → 474 lines each. | |

승격과 커밋은 1 → 2 → 3 → 4. HostServer, worker, installer의 공유 파일은 순차로 편집하고 각 승격의 diff에 해당 항목만 담는다.

| 하던 일 | 시작 | 끝 |
|---|---|---|
| 소켓 프레임, 설정 요청과 hello 포함 | 완성된 프레임 직후, 파싱·큐 진입 전 admission. 부분 프레임은 작업 수에 넣지 않는다. app/Sources/App/HostServer.swift:265∼269 | 응답 프레임 전체 쓰기 또는 쓰기 실패가 확정된 때. app/Sources/App/HostServer.swift:287∼291 · :402. 종료가 확정되기 전까지 거절 프레임도 쓰기 동안 표를 보유한다 |
| Slack | enqueue 전. app/Sources/App/HostServer.swift:409∼419 | 완료 콜백 이후. app/Sources/App/HostServer.swift:420 · :442∼446 |
| Claude | 부모가 helper 준비를 보호하고 비동기 전달 제출 전 자식 예약. app/Sources/App/HostServer.swift:490 · :607 | 전달 및 helper 정리 후 자식 표 반환. 제출 전 실패는 ClaudeDelivery 예약만 반환. app/Sources/App/HostServer.swift:492 · :609 · app/Sources/Core/ClaudeInjector.swift:1110∼1116 |
| 터미널 테스트 | 버튼에서 비동기 제출 전. app/Sources/App/SetupWindowController.swift:1492∼1507 | 실행과 메인 큐 완료 처리 이후. app/Sources/App/SetupWindowController.swift:1510∼1516 |

300초는 요청 완료 보장이 아닌 설치 대기 정책이다. relay의 응답 읽기 제한은 180초이고, Claude 준비만 120초이며 Warp 전달은 수십 분 걸릴 수 있다. app/Sources/Relay/main.swift:41 · app/Sources/Core/ClaudeInjector.swift:1105 · app/Sources/WarpHelper/main.swift:50

| 기대 번들 버전 있음 | 마지막 버전 증거 | lastRequestAt | 주의 |
|---|---|---|---|
| 예 | 같은 버전 | 임의 | 없음 |
| 예 | 다른 버전 | 임의 | 표시 |
| 예 | 명시적 unknown | 임의 | 없음 |
| 예 | 없음 | 있음 | 표시 |
| 예 | 없음 | 없음 | 없음 |
| 아니요 | 임의 | 임의 | 없음 |

| Locale | Title | Instruction | Action |
|---|---|---|---|
| en | The Pull Tab extension in Chrome is out of date | Click ↻ on Pull Tab on the Extensions page. | Open the Extensions page |
| ko | Chrome의 Pull Tab 확장이 이전 버전입니다 | 확장 프로그램 페이지에서 Pull Tab의 ↻를 누르세요. | 확장 프로그램 페이지 열기 |
| ja | Chrome の Pull Tab 拡張機能が古いバージョンのままです | 拡張機能ページで Pull Tab の ↻ をクリックしてください。 | 拡張機能ページを開く |
| zh-Hans | Chrome 中的 Pull Tab 扩展程序版本较旧 | 请在扩展程序页面点击 Pull Tab 的 ↻。 | 打开扩展程序页面 |
| zh-Hant | Chrome 中的 Pull Tab 擴充功能版本較舊 | 請在擴充功能頁面點選 Pull Tab 的 ↻。 | 開啟擴充功能頁面 |

| 요소 | 교체 규칙 |
|---|---|
| 열린 메모 | 메모 칸을 닫고 자리별 버튼 지문·글·순서를 보존. 같은 버튼의 ▾에서 읽음 |
| 결과 미확인, 아직 대기 중인 실행 | 아직 보지 못한 미확인과 대기 중인 실행만 이월. 절반 이상이 보이는 탭 창에 연속 1초 있거나 사용자가 닫으면 본 것으로 셈. 재전송 없음 |
| 목록 결과와 체크 | 결과와 열람 여부, 선택한 행 이월 |
| 상세의 본 안내와 확실한 실패 | 폐기 |
| 신호를 모르는 구형 UI | 표시 없는 탭에는 업데이트 시 주입하지 않음. 최초 설치에서는 우리 버튼이 없는 탭만 주입 |

## 결정 원장

| # | 유형 | 주장/위험 | 결정 | 근거 | 잔여 불확실성 |
|:--|:--|:--|:--|:--|:--|
| D1 | 사용자 | 종료 transport | SIGTERM. 소켓 종료 요청과 종료 Apple event 기각 | 배정 A · app/Sources/App/HostServer.swift:265∼274 | 구형 relay 경쟁 |
| D2 | 사용자 | ↻ 이후 상태 | 초안과 실행 결과 미확인 보존, 자동 재전송 금지 | 배정 D · 전체 계획 7·10번 | 구형 DOM과 CSS 실측 |

| D3 | 드라이버 | 설치 순서와 재기동 | Stage → 종료 대기 → 두 rename → LaunchServices 등록·서명 비교·옛 이름 제거 → 그 자리에서 돌고 있으면 같은 함수로 한 번 더 종료 대기 → open. 공용 잠금 없이 relay 변경 0줄 | tools/install-app.sh:22∼74 · app/Sources/Relay/main.swift:14∼30 | 두 번째 확인 뒤 늦게 나타나는 LaunchServices 실행은 문서에 한 문장 |
| D4 | 드라이버 | 기다리는 시간과 실패 | 매 대기 300초. 1초를 넘으면 목적과 상한을 알린다. 첫 대기 만료는 스테이징만 지우고 1로 종료. 아직 일하는 중이며 변경 없음, 자연 종료 뒤 재실행 또는 사용자가 강제 종료 후 재실행하라고 안내 | 멈춘 앱에서의 재설치 비용 · Warp 전달 장기화 | 두 번째 대기 만료는 이미 교체됨을 알리고 1로 종료 |
| D5 | 드라이버 | LaunchServices가 종료를 늦게 인식 | open을 짧게 여러 번 재시도. 계속 실패하면 설치 성공으로 끝내고 수동 열기 안내 | tools/install-app.sh:123 | 실제 지연 실측 |
| D6 | 드라이버 | uninstall의 즉시 종료 | 앱 신호만 KILL. helper 신호 유지 | uninstall.sh:19∼26 | |
| D7 | 드라이버 | 자식이 SIGTERM 무시를 상속 | SIG_IGN 대신 빈 처리기와 dispatch source. exec한 자식이 SIGTERM으로 종료됨을 검사. --headless-server에도 동일 처리 | runProcess의 시간 초과 종료 계약 | |
| D8 | 드라이버 | 일관된 종료 판정과 거절 | 소켓은 app_shutting_down과 command_not_sent: true. Slack·터미널 테스트는 기존 실패 자리에 같은 문구. 언어 재시작은 공통 원장, ClaudeDelivery의 helper 소유권과 depart() 유지 | app/Sources/App/Settings.swift:210∼221 · app/Sources/App/HostServer.swift:409 · app/Sources/App/SetupWindowController.swift:1492 | |
| D9 | 드라이버 | 실제 셸 검사 | 읽어 들일 수 있는 함수 파일 우선 검토. 가짜 앱과 임시 INSTALL_DIR 사용 | 설치 스크립트의 검사용 분기 불필요 | |
| D10 | 드라이버 | 확장 지문 | 번들 복사 후 서명 전, 정렬한 상대 경로의 shasum -a 256 출력 줄을 다시 해시하여 앞 8자리 사용. 원본 manifest 유지 | app/build.sh:31∼38 | |
| D11 | 드라이버 | 버전 증거 | hello와 모든 실행에 로드된 version_name 또는 unknown. 버전 없는 실행은 레거시. 마지막 관측은 버전과 시각 한 쌍. 깨진 프레임과 설정 요청은 버전 기록 유지. hello만 lastRequestAt 제외, 실행 큐 밖에서 답하고 실패는 무음 | 후속 안내는 열린 뒤 수신 시각만 비교 | Chrome 재시작 후 첫 실행 전까지 주의가 남을 수 있고 ↻도 무해함을 문서화 |
| D12 | 드라이버 | 주의 문구 | warning 사용. 기존 확장 페이지 열기 문구가 있으면 키 재사용. 일본어 제목 확정 | 옛 확장도 실행 가능 | |
| D13 | 드라이버 | 열린 탭 주입 | manifest 목록 그대로, 탭당 실행 확인 한 번. 문서 ID와 예약 없음. 탐색 경쟁에서 최상위 const 충돌이 두 번째 사본을 막는다. 잠든 탭 제외, 얼어 있는 탭은 독립 처리 | 문서 ID 고정 · 스타일 먼저 · 늦춘 확인은 카드 오류를 없애지 못해 채택하지 않음(실측) | 카드 오류 실측 |
| D14 | 드라이버 | 넘겨받기 | 초안, 대기열의 미확인, 대기 중인 실행, 목록 결과와 열람 여부, 선택한 행을 이월 | 본 안내와 확실한 실패의 재표시를 막음 | DOM의 JSON은 페이지가 꾸밀 수 있음 |
| D15 | 드라이버 | 신호 이전 버전과 CSS | 표시가 있어야 업데이트 주입. 최초 설치는 기존 버튼이 없는 탭에도 주입. CSS 제거·이름 공간 변경 없음 | 구형 사본은 다른 페이지의 실행이나 닫힌 초안을 넘기지 못함 | 시트 잔류 실측 |
| D16 | 드라이버 | 착수 시점 | 앱 쪽 두 PR이 머지되어 작업 항목 1은 바로 시작한다. 2∼4는 확장 PR 머지 뒤에 시작한다 | 배정 r1 | |
| D17 | 드라이버 | 세 번째 검토 no | 화면 밖의 미확인 안내는 Esc에서 보존, 저장소 초안은 페이지별로 분리, 같은 결과와 버튼이면 안내와 타이머 유지 | 이 브랜치가 만든 회귀 셋 | |
| D18 | 드라이버 | 받아들이지 않은 지적 | 닫은 뒤 2초 몸체 잠금은 기존 상태 표시 규칙. 표시 없는 옛 탭은 안전한 인계 불가. 확정 실패는 재실행 안전. 다른 검색의 안내는 원래 검색의 행 결과를 옮기지 않음 | 기존 규칙 유지 | |

## 전수 소탕 표

| 대상 | 판정 | 코드로 알 수 없는 이유 또는 파일:행 |
|:--|:--|:--|
| relay 제한을 종료 상한으로 사용 | 반박 | app/Sources/Relay/main.swift:41∼49 · app/Sources/App/HostServer.swift:485∼497 |
| locale의 기존 ClaudeDelivery 판정만 사용 | 반박 | app/Sources/App/Settings.swift:210∼221 · app/Sources/App/HostServer.swift:397∼402 · app/Sources/App/SetupWindowController.swift:1492∼1516 |
| 모든 프레임을 첫 요청으로 기록 | hello 예외 | app/Sources/App/HostServer.swift:265∼274 |
| 기존 설정 요청에 버전 추가 | 기각 | main app/Sources/Core/SettingsRequest.swift:12∼17 |
| 버튼 재삽입만으로 모든 상태 이월 | 반박 | extension/content.js:661 · :941∼957 · :1136∼1160 · :1766∼1798 |
| 구형 타이머·observer, CSS | 실측 | extension/content.js:1599 · :1862∼1870. 구형 CSS의 실제 Chrome 문서 수명과 최신 cascade는 드라이버 실측 |
| install/uninstall 종료 공유 | 기각 | uninstall.sh:19∼26 · :41. helper와 설치 자산 제거의 경계가 다르다 |

## 라운드 로그

### R0

- 설계 검토 1회, 결정 반영

- 두 번째 판정 no, 주입과 인계 규칙 축소
- 두 번째 판정의 규칙을 문서와 회귀 검사에 반영
- 실제 Chrome 확인 — 새로고침 두 번 · 첫 설치 · 탭 30개 · 옛 버전 셋 · 무작위 104회(50동작) 모두 이상 없음

- 네 번째 판정의 두 건 반영 — 다시 누를 때 안내 위치 재계산, 업데이트 전 준비를 명령보다 먼저 안내

- 다섯 번째 판정의 두 건 반영 — 안내의 절반이 보이면 자리를 유지하고, 탭의 증상으로 새로고침 여부를 안내

## 열린 질문

- 없음. Chrome과 LaunchServices 관측은 드라이버 실측 표에 남겼다.
