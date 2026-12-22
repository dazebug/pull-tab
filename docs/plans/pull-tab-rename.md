# pull-tab-rename

- 절차 정본: drive-agent-loop 스킬
- 대상: `dazebug/terminal-checkout` · macOS 앱과 Chrome 확장
- 시작 커밋: `2b19cd8`
- 기준 트리: `/Users/choongjaelee/Codes/terminal-checkout/.claude/worktrees/pull-tab-review` (`worktree-pull-tab-review`) · 작업 트리: `/Users/choongjaelee/Codes/terminal-checkout-pull-tab-work` (`pull-tab-rename`)
- 현재: R1 · 마지막 승격 51ca152 · 리뷰 중 없음 · 게이트 green
- 최근 검증자 판정: 이 계획으로 시작하는 데 합의한다. 확인하지 못한 것은 로그인 항목 승계 하나다. · 원문 사용자 설계 리뷰 판정

## 배경 — 확인한 원천

- [저장소 작업 지침](../../CLAUDE.md) · relay와 앱의 실행 책임 분리, 확장 ID와 설치 경로의 호환성 계약
- [서명과 권한](../context/signing-and-permissions.md) · ad-hoc 서명 변경 후 기존 Accessibility 권한 행이 남았던 사고
- [설치 스크립트](../../install.sh) · 기존 경로에서 cdhash를 읽고 대상 경로에서 교체 실패 시 되돌리는 현재 계약
- [앱 설치 코드](../../app/Sources/App/Installer.swift) · 시작 시 Native Host 매니페스트의 relay 절대 경로 검사와 갱신
- [제거 스크립트](../../uninstall.sh) · 앱 등록 해제와 Warp 호환 파일 정리

## 목표

앱, Chrome 확장, 설정 창, 옵션 페이지와 README 4개 언어가 Pull Tab을 표시하고 새 앱·툴바 아이콘을 사용한다.
설치가 성공하면 기존 설치가 Pull Tab.app으로 교체되며, 기존 설정과 Chrome 연결이 이어진다.
제거 시 두 이름의 설치 번들이 모두 정리된다.
드라이버가 머지 직전에 GitHub 저장소를 `dazebug/pull-tab` 으로 바꾼다.

## 완료의 정의

- 반드시 재현해 막아야 할 실패는 옛 앱과 새 앱이 함께 남음, 옛 앱에서 올라온 사용자의 Accessibility 재설정이 건너뛰어짐, 교체 실패 때 옛 앱까지 사라짐, 제거 스크립트가 옛 이름 앱을 남김, 식별자가 바뀌어 설정이나 확장 연결이 끊김이다.
- acceptance oracle은 드라이버가 실행 결과와 종료 코드를 기록한다. 드라이버 기준선은 `swift test` 860개(AppTests 257, CoreTests 603, 건너뜀 1) 통과, `node exit 0` · `# tests 427` · `# pass 427` · `# fail 0` · `all 5 live catalogues carry the same names and argument bindings as en` · `locales exit 0` 이다. `node --test` 와 `node tools/check-locales.js` 로 이름 일치·예외 목록·카탈로그를 검증하고, Swift 테스트는 임시 경로와 대역으로 실제 스크립트 블록의 교체·복원·제거 순서를 검증한다. 빌드·번들 검증·e2e와 브라우저·GUI 확인은 드라이버 환경에서 수행한다. 옛 앱에서 갱신한 뒤 매니페스트가 새 relay 절대 경로를 가리키고 이전 확장 ID와 저장 설정으로 연결되는지, Slack 패널 확인 안내가 나오는지, 새 아이콘과 이름이 표시되는지 확인한다.
- 코퍼스는 앱 카탈로그 5개, 확장 카탈로그 5개, README 4개와 시작 트리의 `rg -n 'Terminal Checkout'` 43개 파일 167줄이다. 회귀 테스트의 배포 소스 범위는 항목 1의 앱·확장과 항목 2의 스크립트이며 문서와 테스트 픽스처는 제외한다.
- 원자성·부분 실패·롤백 경계는 스테이징과 두 rename이다. 새 경로에 이미 설치된 번들은 교체 실패 시 기존 복원 경로를 따른다. 옛 이름 번들은 교체 성공과 cdhash 비교·Accessibility 재설정 판정이 끝난 뒤, 앱을 띄우기 직전 마지막 단계에서 등록 해제·삭제한다. 그 전에 중단되면 옛 번들이 남고, 재실행이 옛 번들의 cdhash로 같은 이행을 반복한다. 옛 번들 삭제가 실패하면 표준 오류에 수동 삭제 경로를 안내하고 설치 완료 안내와 실행으로 이어진다. 이전 cdhash는 옛 번들, 새 이름의 설치 번들 순서로 읽힌 첫 값을 쓴다. cdhash 두 값이 읽히고 다를 때만 기존 Accessibility 재설정 경로를 탄다.

## 상정 행위자 — 누가 이 실패를 일으킬 수 있는가

- 기존 사용자는 옛 앱만 있거나 두 번들이 있는 상태에서 업데이트하거나 제거할 수 있고, 로그인 항목 및 기존 Accessibility 권한을 가지고 있을 수 있다.
- 설치·빌드 프로세스는 복사 또는 rename 중 실패할 수 있다.
- LaunchServices는 동일한 번들 ID의 여러 경로를 후보로 삼을 수 있다.
- Chrome은 기존 ID와 로드 경로를 사용하며 Native Host 매니페스트가 가리키는 실행 파일을 요청한다.

## 비목표 — 건드리지 않는다

- README GIF 3개와 홍보 영상은 별도 제작한다. Slack 기능은 유지한다.
- 로컬 호환성 식별자, 저장 키, 버전, 예시 저장소 URL 및 기존 사용자 설정의 값은 유지한다.
- GitHub 저장소 이름 변경은 드라이버가 머지 직전에 수행한다.

## 불변 원칙

- 주 구현자의 쓰기 범위는 전용 clone의 코드·스크립트·아이콘·계획 파일이다. 문서 구현자는 별도 clone에서 작업한다. 메인 체크아웃과 기준 트리에 쓰지 않고 로컬 메모는 작업 트리의 `.git/` 아래에 둔다.
- 이번 배정은 초안에서 종료한다. 이후 항목별 커밋, amend 금지, 가능하면 red 후 green 순서로 검증한다. 저장소 문구는 영어로 작성하고 계획 파일은 한국어로 작성한다. 계획 번호·원장 식별자·라운드 용어는 코드·주석·저장소 문서·커밋 본문으로 옮기지 않는다.
- 게이트 판정은 드라이버가 한다. 환경 오류 원문을 기록하고 성공이나 구현 회귀로 판정하지 않는다. 주 구현자의 샌드박스에서는 `swift test` · 브라우저 · GUI를 실행하지 않는다. 실제 사용자 앱을 건드리는 `./install.sh` · `./uninstall.sh` · `tccutil` · `pkill` · `lsregister` · `open` 은 실행하지 않는다.

## 배치 점검 (0라운드)

모드: ultrafast

| 점검 | 결과 |
|:--|:--|
| worktree 경로 무시 | ignored |
| `worktree.baseRef` | N/A(전용 clone) |
| 에이전트 첫 보고 | `/Users/choongjaelee/Codes/terminal-checkout-pull-tab-work` · `pull-tab-rename` · `2b19cd8` (`git status --short --branch` · `git log --oneline -15`) |
| 병렬 구현자 | 주 구현자는 위 clone에서 항목 1∼3과 계획 파일, 문서 구현자는 `/Users/choongjaelee/Codes/terminal-checkout-pull-tab-work2` 의 `pull-tab-docs` 에서 항목 4∼5 담당. 주 구현자 thread `01a29d6b-51e0-7fd0-879c-7aa465096f9e`. 계획 파일은 주 구현자만 수정 |
| 리포 오버레이와 무시 여부 | 있음(추적 중인 파일이라 이번에 고치지 않는다) |
| cmux 패널 | N/A |
| 트리별 의존성 동기화 | 외부 의존성 없음 |
| git 밖 로컬 자산 | `/tmp/tc-pull-tab/assets/` · `find` 로 ICNS와 확장 PNG 4개 경로 확인. 환경 변수 지정 없음 |
| 증분 리뷰 소요 | 미측정 |

## 작업 항목

| # | 항목 | 부류 | 확정 결함 | 파일 집합 | 의존 | 상태 | 근거 | 승격 |
|:--|:--|:--|:--|:--|:--|:--|:--|:--|
| 1 | 앱·확장 이름을 Pull Tab으로 정렬 | 표시 이름 | — | `app/Sources/**` · `app/Info.plist` · `extension/**` 의 문자열 · `tools/check-locales.js` 의 기준 해시 · `tests/i18n.test.js` · 관련 Swift 테스트 · `tests/product-name.test.js` (스크립트 제외) | — | verified | 드라이버 재실행: `swift test` 860개 통과(건너뜀 1) · `node --test` 429개 통과 · `node tools/check-locales.js` 통과 · red: `node --test tests/product-name.test.js` → tests 2, pass 0, fail 2 · `node --test` → tests 429, pass 429, fail 0 · `node tools/check-locales.js` → all 5 live catalogues carry the same names and argument bindings as en · `swift build --build-tests` → Build complete! (13.84초), swift exit 0 (컴파일만) | e76478b |
| 2 | 설치·제거·빌드 경로를 이행 | 설치 이행 | (a) 옛 번들 cdhash 누락 (b) 교체 실패 시 옛 앱 손실 (c) 성공 후 동일 ID 번들 잔존 (d) 제거 누락 (e) 옛 이름 앱만 있을 때 교체 실패 문구가 없는 `.previous` 경로를 안내. 새 이름의 이전 번들 복원 성공·실패는 기존 안내를 유지하고, 옮겨 둔 번들이 없으면 이전 앱이나 `.previous` 경로를 언급하지 않으며 옛 이름 앱이 있으면 그대로 남았다고 안내 | `install.sh` · `uninstall.sh` · `app/build.sh` · `app/verify-bundle.sh` · `app/e2e.sh` · `app/Tests/AppTests/ExtensionCopyTests.swift` · `app/Tests/CoreTests/CoreTests.swift` · `tests/product-name.test.js` (스크립트 범위 추가) | 1의 이름 및 회귀 테스트 | verified | 드라이버 재실행: `swift test` 864개 통과(건너뜀 1) · `node --test` 429개 통과 · `node tools/check-locales.js` 통과 · `app/build.sh` · `app/verify-bundle.sh` 통과 · `app/e2e.sh` 13개 통과 · `python3 .git/migration-check.py` 로 배포 블록과 Swift 대역을 셸에서 실행 → 변경 전 4건 FAIL, 변경 후 4건 PASS(종료 0·1·73·0) · `bash -n` 대상 5개 모두 종료 0 · `node --test` 429개 통과 · `swift build --build-tests` → Build complete! (1.58초), 종료 0(컴파일만) | 8c9e69d |
| 3 | 드라이버가 렌더링한 아이콘으로 교체 | 배포 자산 | — | `/tmp/tc-pull-tab/assets/AppIcon.icns` → `app/AppIcon.icns` · `/tmp/tc-pull-tab/assets/extension/icon{16,32,48,128}.png` → `extension/icons/` · `/tmp/tc-pull-tab/assets/icon.png` → `docs/assets/icon.png` · `/tmp/tc-pull-tab/assets/app-icon.svg` → `docs/assets/app-icon.svg` · `/tmp/tc-pull-tab/assets/extension-icon.svg` → `docs/assets/extension-icon.svg` | — | verified | `cmp` 8개 종료 0 · `file` PNG 16·32·48·128·192 px 정사각형, ICNS 128919바이트, SVG 2개 · 새 테스트 0개 | d9519d7 |
| 4 | 영어 문서 이름과 링크 갱신 | 문서 | — | 문서 구현자 · `README.md` · `CONTRIBUTING.md` · `SECURITY.md` · `CLAUDE.md` · `docs/` 의 해당 문서 | 1∼3의 배포 계약 | verified | 문서 구현자 완료 | fd167fe |
| 5 | README 번역 3개 갱신 | 번역 | — | 문서 구현자 · `README.ko.md` · `README.ja.md` · `README.zh-Hant.md` | 4의 영어 README 커밋을 번역 첫 줄에서 참조 | verified | 문서 구현자 완료 | 6ce9f22 |
| 6 | 이전 서명 조회와 옛 번들 제거 실패 처리 | 설치 이행 정정 | (a) 옛 번들의 cdhash를 읽지 못하면 새 이름의 설치 번들을 조회하지 않음 (b) 제거 실패 전에 완료를 출력하고 실행 없이 종료 | `install.sh` · `app/Tests/AppTests/ExtensionCopyTests.swift` | 2의 설치 이행 | claimed | `python3 .git/migration-final-check.py` → 변경 전 3 FAIL, 변경 후 3 PASS(신규 2건·출력 순서 1건) · `bash -n install.sh` 종료 0 · `node --test` 429개 통과 · `swift build --build-tests` → Build complete! (2.09초), 종료 0 | |

## 결정 원장

| # | 유형 | 주장/위험 | 결정 | 근거 | 잔여 불확실성 |
|:--|:--|:--|:--|:--|:--|
| D1 | 사용자 | 제품 이름 | Pull Tab 확정. 이름 재논의 없음 | 사용자 배정 | — |
| D2 | 사용자 | 변경 범위 | 앱·확장·설정 창·옵션 페이지·README 4개 언어의 이름, 각 README 첫머리의 이전 이름 한 줄, 앱·툴바 아이콘, 새 앱 설치 후 옛 앱 삭제. GitHub는 드라이버가 머지 직전 `dazebug/pull-tab` 으로 변경 | 사용자 배정 | — |
| D3 | 사용자 | 설치의 연속성 | 번들 ID `com.dazebug.terminal-checkout` · `~/Library/Application Support/TerminalCheckout` · Native Host `com.dazebug.terminal_checkout` · manifest `key` 유지 | 사용자 배정 | — |
| D4 | 사용자 | 제외 범위 | README GIF 3개와 홍보 영상은 별도 제작. Slack 기능 제거 제외 | 사용자 배정 | — |
| D5 | 드라이버 | 서로 다른 시점에 갱신되는 앱·확장과 이전 파일 인식 | `TerminalCheckout` · `terminal-checkout-relay` · `terminal-checkout-warp-helper` · `TERMINAL_CHECKOUT_SOCKET` · Warp Tab Config 파일 이름과 머리말 상수(`warpTabConfigHeader` · `warpTabConfigLegacyHeader` 등) · 저장 키 · SwiftPM 패키지·타깃 · 테스트 URL `dazebug/terminal-checkout` · 버전 2.0.0 유지 | 드라이버 설계 · `app/Sources/Core/Paths.swift` · `app/Sources/Core/WarpControl.swift:37` | — |
| D6 | 드라이버 | Swift 이름의 일관성 | `appDisplayName` 을 정본으로 쓰고 `ShellPayload` 등 리터럴 요구 지점과 `.strings` 는 리터럴 유지 | `app/Sources/Core/Paths.swift:5` · `app/Sources/App/SetupWindowController.swift:411` | — |
| D7 | 드라이버 | 죽은 권한 행·교체 실패·동일 ID 후보 | 예전 cdhash는 옛 이름 번들이 있으면 거기서, 없으면 새 이름 번들에서 읽는다. 새 번들 교체 성공 뒤에만 cdhash 비교와 Accessibility 재설정 판정을 마치고, 앱을 띄우기 직전 마지막 단계에서 옛 번들을 `lsregister -u` 하고 삭제한다. 교체 실패 시 옛 번들을 보존한다 | `install.sh:131` · `install.sh:160` · `docs/context/signing-and-permissions.md:11` · `app/Sources/Relay/main.swift:16` | — |
| D8 | 드라이버 | 로그인 항목 사용자의 설정 | 설치 시 옛 앱의 `--unregister-login-item` 호출 금지. 옛 앱을 교체하면 설치 출력과 README에서 Slack 패널의 설정을 한 번 확인하도록 안내 | `app/Sources/App/LoginItem.swift:20` · `app/Sources/App/LoginItem.swift:33` | macOS의 자동 승계 미확인 |
| D9 | 드라이버 | 같은 번들 ID의 잔존 파일 | 제거 시 두 설치 번들을 정리. 빌드는 옛 `app/build/Terminal Checkout.app` 도 삭제 | 드라이버가 `NSWorkspace.urlsForApplications(withBundleIdentifier:)` 에서 빌드 경로도 후보로 확인 · `app/build.sh:9` | — |
| D10 | 드라이버 | 이름 회귀 | `tests/product-name.test.js` 하나에서 plist 두 이름·`appDisplayName`·5개 `extName`·`APP_NAME` 값과 번들 ID를 검증. 배포 소스의 옛 이름 발생 위치와 이유를 담은 정확한 예외 목록을 대조. README·문서 제외. 항목 2에서 스크립트 검사 추가 | 드라이버 설계 | — |
| D11 | 드라이버 | 구현자 소유권 | 주 구현자는 코드·스크립트·아이콘·계획. 문서 구현자는 지정 clone에서 README 4개·CONTRIBUTING·SECURITY·CLAUDE·docs 담당 | 드라이버 배정 | — |

## 전수 소탕 표

| 대상 | 판정 | 코드로 알 수 없는 이유 또는 파일:행 |
|:--|:--|:--|
| plist·Swift 화면·로그·오류·Native Host 설명 | 변경 | `app/Info.plist:8` · `app/Info.plist:18` · `app/Sources/App/SetupWindowGeneralPane.swift:317` · `app/Sources/App/HostServer.swift:44` · `app/Sources/Core/NativeHostManifest.swift:14` · `app/Sources/Core/TerminalRunner.swift:50` · `app/Sources/Relay/main.swift:36` |
| Swift 카탈로그 5개·연결 테스트 출력 | 변경 | `app/Sources/App/Resources/en.lproj/Localizable.strings:64` · `app/Sources/App/SetupWindowController.swift:411` |
| Warp 제목·생성 문구·옛 머리말 | 제목과 새 생성 문구 갱신, 옛 머리말은 정확한 예외 | `app/Sources/Core/WarpControl.swift:37` · `app/Sources/Core/WarpControl.swift:113` · `app/Tests/CoreTests/CoreTests.swift:4020` |
| 종료 메뉴와 Warp 탭 제목 | `appDisplayName` 이 메뉴의 지역화 인수와 TOML 인용 문자열로 전달된다. 한 칸 공백이 있는 새 이름을 Warp 테스트 기대값에 반영 | `app/Sources/App/AppDelegate.swift:112` · `app/Sources/Core/WarpControl.swift:114` · `app/Tests/CoreTests/CoreTests.swift:4020` |
| 내보내기 파일명 | `pull-tab-settings-…` 으로 변경. 가져오기는 파일 크기와 JSON 내용을 검사하며 파일명은 읽지 않는다 | `extension/options.js:1080` · `extension/options.js:1111` · `extension/options.js:1138` |
| 접근성 라벨·알림·로그 | 옵션의 제품명이 들어가는 제목은 i18n 탐침에서 확인. 설정 창의 제품명은 텍스트 필드로 전달된다. NotificationCenter 이름과 로그 subsystem은 내부 식별자. 표시되는 오류 및 콘솔 접두사는 변경 | `tests/i18n.test.js:1686` · `app/Sources/App/SetupWindowGeneralPane.swift:317` · `app/Sources/App/Settings.swift:197` · `app/Sources/Core/Logging.swift:8` · `extension/defaults.js:410` |
| 확장 옵션 제목·헤더·콘솔·5개 카탈로그 | 변경 | `extension/options.html:5` · `extension/options.js:165` · `extension/options-shell.js:88` · `extension/defaults.js:410` · `extension/_locales/en/messages.json:3` · `extension/_locales/en/messages.json:562` |
| i18n 소스 탐침·예외·카탈로그 기준 해시 | 갱신 | `tests/i18n.test.js:1477` · `tests/i18n.test.js:2011` · `tools/check-locales.js:204` |
| 설치·복원·제거 | 이행 대상. 옛 설치 경로와 Warp 제거 패턴은 정확한 예외 | `install.sh:131` · `install.sh:160` · `uninstall.sh:82` · `uninstall.sh:86` · `app/Tests/AppTests/ExtensionCopyTests.swift:200` · `app/Tests/CoreTests/CoreTests.swift:5248` · `app/Tests/CoreTests/CoreTests.swift:5287` |
| 빌드·번들 검증·e2e | 새 경로 사용 및 옛 빌드 번들 제거 | `app/build.sh:9` · `app/verify-bundle.sh:37` · `app/e2e.sh:7` |
| 설치 경로와 숨김 스테이징·복원 경로 | 새 `APP_NAME` 에서 세 경로를 파생. 옛 경로는 cdhash 조회와 완료 시 제거에 사용 | `install.sh:10` · `install.sh:133` · `install.sh:159` |
| 옛 빌드·설치 경로의 예외 | 빌드 산출물 제거와 설치·제거 이행에서만 옛 앱 경로 사용. 이름 테스트에서 예외 대조 | `app/build.sh:13` · `uninstall.sh:87` · `tests/product-name.test.js` |
| CI·훅·도구의 번들 참조 | CI는 빌드와 검증 스크립트를 호출한다. `.github/workflows/` · `.githooks/` · `tools/` 에서 옛 번들·스테이징·복원 경로 참조 0건 | `.github/workflows/ci.yml:22` · `.github/workflows/ci.yml:27` |
| 매니페스트 relay 절대 경로 | 기존 시작 시 갱신 경로를 업그레이드 검증에 포함 | `app/Sources/App/Installer.swift:19` · `app/Sources/App/Installer.swift:196` |
| 툴바·앱 아이콘과 README 아이콘 | 항목 3에서 교체하고 원본 SVG 두 개 추가 | `extension/manifest.json:33` · `app/build.sh:20` · `README.md:3` |
| 확장 매니페스트·옵션 페이지·테스트 | 매니페스트의 설치 아이콘 4개와 툴바 2개 경로 그대로 사용. 옵션 페이지에서 해당 아이콘 파일을 직접 참조하는 곳 없음. 기존 테스트가 아이콘 경로와 로케일 간 일치를 검사 | `extension/manifest.json:33` · `tests/i18n.test.js:165` · `tests/i18n.test.js:291` |
| 앱 번들·설정 창·테스트 | 빌드가 ICNS를 복사하고 plist가 지정. 설정 창 헤더와 General 툴바는 AppKit 앱 아이콘 사용 | `app/build.sh:21` · `app/Info.plist:11` · `app/Sources/App/SetupWindowGeneralPane.swift:309` · `app/Sources/App/SetupWindowController.swift:520` · `app/Tests/AppTests/SetupWindowLayoutTests.swift:125` |
| README 4개·원본 SVG·렌더링 | 4개 README가 공통 PNG를 참조. 새 SVG 원본 2개를 배치. 추적 중인 렌더링 스크립트나 이전 원본 없음. 이전 ICNS 기반 절차는 기존 설계 문서에 남음 | `README.md:3` · `README.ko.md:4` · `README.ja.md:4` · `README.zh-Hant.md:4` · `docs/context/product-name.md:35` · `docs/context/setup-window-design.md:75` |
| README 데모 GIF 3개·홍보 영상 | 이전 제품 표시가 남는 범위 밖 자산 | `docs/assets/demo.gif` · `docs/assets/demo.ko.gif` · `docs/assets/demo.zh-Hant.gif` |
| 문서의 제품명·설치 예시·GitHub URL | 문서 항목에서 현재 사용 안내 갱신. 이력에 기록된 옛 이름은 맥락 보존 | `README.md:9` · `README.md:450` · `CONTRIBUTING.md:8` · `SECURITY.md:5` · `docs/new-terminal-checklist.md:267` |
| 번들 ID·데이터 경로·Native Host 이름·확장 key·실행 파일·버전·저장 키·테스트 예시 URL | 유지 | `app/Sources/Core/Paths.swift:4` · `app/Info.plist` · `extension/manifest.json` · `app/Package.swift` |

## 라운드 로그

### R0

#### 설계 리뷰 — 초안(첫 커밋 전)

- 반박: 옛 번들을 권한 판정 전에 지우면 중단 후 재실행에서 옛 cdhash를 잃는다.
- 반박: 옮겨 둔 번들이 없는 교체 실패에서 존재하지 않는 복원 경로를 안내한다.
- 반박: README 아이콘과 원본 SVG 두 개가 아이콘 항목에서 빠졌다.
- 반박: 로그인 항목 승계 미확인은 D8에 두고 드라이버가 실제 맥에서 확인한다.
- 처리: 모두 반영
- 실측: 드라이버 기준선은 완료의 정의에 기록.
- 판정: 이 계획으로 시작하는 데 합의한다. 확인하지 못한 것은 로그인 항목 승계 하나다.

## 열린 질문

- 없음.
