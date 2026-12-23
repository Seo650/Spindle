# Spindle

[English](README.md) | 한국어

Spindle은 하던 일을 멈추지 않고 Obsidian에 짧은 마크다운 메모를 남기는 macOS용 오픈 소스(MIT) 메뉴 막대 앱입니다.

![Spindle 팝업](docs/popup.ko.png)

- 메뉴 막대에만 있습니다. Dock 아이콘이 없고 Cmd-Tab 전환에도 나오지 않습니다.
- 압정 아이콘을 클릭하거나 Ctrl+Option+N(설정에서 바꿀 수 있습니다)을 누르면 아이콘 아래에 팝업이 열리고 마크다운을 입력할 수 있습니다.
- Cmd+Return으로 메모를 저장하고 팝업을 닫습니다. Shift+Cmd+Return은 가장 최근 메모 끝에 내용을 추가합니다.
- Esc를 누르거나 바깥을 클릭하면 팝업이 닫힙니다. 초안은 그대로 남고, 앱을 다시 시작해도 유지됩니다.
- Cmd+1~9로 즐겨찾기 폴더를 고르고, Cmd+O로 폴더를 검색하고, Cmd+,로 설정을 엽니다.
- Obsidian이 꺼져 있어도 동작합니다.
- 화면은 한국어, 영어, 일본어, 중국어(간체), 스페인어를 지원합니다.
- 네트워크에 접속하지 않고 분석 도구도 쓰지 않습니다.

## 요구 사항

- macOS 14 Sonoma 이상, Apple silicon 또는 Intel
- Obsidian, 또는 직접 추가한 폴더. Spindle은 Obsidian 자체 설정 파일에서 보관함(vault)을 찾고 폴더를 직접 읽고 쓰므로, Obsidian이 실행 중이지 않아도 됩니다.

## 설치

### Homebrew (권장)

```sh
brew install --cask Seo650/tap/spindle
```

이렇게 설치하면 경고 없이 바로 열립니다. Spindle은 자체 인증서로 서명한 무료 앱이고 유료 Apple 계정이 필요한 공증을 받지 않았습니다. 그래서 macOS가 내려받은 파일에 붙이는 차단 표시(quarantine)를 설치 과정에서 지웁니다. 설치 전에 [cask 내용](https://github.com/Seo650/homebrew-tap/blob/main/Casks/spindle.rb)을 볼 수 있습니다. 이름은 위처럼 전체를 적습니다. 줄여 적으면 Homebrew가 외부 탭을 신뢰할지 따로 묻습니다.

### 직접 내려받기

1. [Releases](https://github.com/Seo650/Spindle/releases/latest)에서 최신 `Spindle-x.y.z.zip`을 받아 압축을 풀고 `Spindle.app`을 응용 프로그램 폴더로 옮깁니다.
2. macOS는 공증받지 않은 앱을 막습니다. 처음 열기 전에 터미널에서 한 번 실행합니다.

```sh
xattr -dr com.apple.quarantine /Applications/Spindle.app
```

<a id="open-anyway"></a>

<details>
<summary>터미널 없이 열기: 「그래도 열기」</summary>

1. Spindle을 엽니다. macOS가 앱을 확인할 수 없다고 하면 「완료」를 클릭합니다.
2. 시스템 설정 > 개인정보 보호 및 보안을 열고 「보안」까지 내립니다.
3. 「그래도 열기」를 클릭하고 암호를 입력합니다. 이 버튼은 실행이 막힌 뒤 한 시간쯤만 보입니다. 사라졌으면 Spindle을 다시 엽니다.

macOS 15부터는 Control-클릭 > 열기로 열 수 없습니다.

</details>

### 직접 빌드하기

자기 Mac에서 빌드한 앱에는 차단 표시가 붙지 않습니다. [소스에서 빌드](#소스에서-빌드)를 봅니다.

## 첫 실행

보관함이 iCloud Drive 안에 있으면 Spindle이 처음 그 폴더를 열 때 macOS가 iCloud Drive 접근을 물어볼 수 있습니다. 메모를 저장할 수 있도록 허용합니다.

### 폴더 고르기

Spindle은 Obsidian 설정 파일에서 보관함을 찾아 목록에 보여 줍니다. 메모를 저장할 폴더를 고릅니다. 설정에서 폴더를 직접 추가할 수도 있습니다. 폴더를 고르면 짧은 사용법이 나오고, 바로 쓰기 시작하면 지워집니다.

처음 실행할 때 로그인 항목에 등록되어, 맥에 로그인하면 함께 열립니다. 설정에서 끌 수 있습니다.

## 사용법

| 단축키 | 동작 |
| --- | --- |
| Ctrl+Option+N | 메뉴 막대 아이콘 아래에 팝업을 엽니다. 설정에서 바꿀 수 있습니다. |
| Cmd+Return | 새 메모로 저장하고 닫습니다. |
| Shift+Cmd+Return | 가장 최근 메모에 내용을 추가합니다. |
| Cmd+1~9 | 즐겨찾기 폴더를 고릅니다. |
| Cmd+O | 폴더 검색을 엽니다. |
| Cmd+, | 설정을 엽니다. |
| Esc | 팝업을 닫습니다. 초안은 남습니다. |

팝업 바깥을 클릭해도 닫히고, 초안은 앱을 다시 시작한 뒤에도 남습니다.

- 「새 메모」와 「이어 쓰기」가 있습니다. 「이어 쓰기」를 고르면 Spindle로 저장한 최근 메모 5개가 나오고, 그중 하나에 덧붙입니다.
- 팝업에서 고른 폴더는 그 메모에만 적용됩니다. 다음에도 쓰려면 「기본으로 지정」을 클릭합니다.
- 폴더 검색에서 없는 이름을 적으면 그 폴더를 바로 만들 수 있습니다. `수업/과제`처럼 적으면 둘 다 만듭니다.
- 오른쪽 위 단추로 Obsidian을 엽니다. 「새 메모」에서는 보관함을, 「이어 쓰기」에서는 고른 메모를 엽니다.
- 첫 줄이 파일 이름이 됩니다. 같은 이름의 파일이 이미 있으면 덮어쓰지 않고 이름에 번호를 붙입니다.
- Spindle은 메모에 `date` 속성을 추가합니다. 설정에서 끌 수 있습니다.
- 추가한 내용은 파일 끝에 `### 2026-12-23 내용추가`(영어 인터페이스: `### 2026-12-23 Added`) 같은 제목 아래에 붙습니다. 제목은 하루에 하나입니다.

## 메모가 저장되는 곳

Spindle은 선택한 보관함 폴더에 `.md` 파일로 메모를 저장합니다. 「새 메모」에서 이렇게 입력하면

```text
읽을 책

- 디자인과 인간 심리
- 생각에 관한 생각
```

그 폴더에 `읽을 책.md`가 이렇게 저장됩니다.

```markdown
---
date: 2026-12-23
---

읽을 책

- 디자인과 인간 심리
- 생각에 관한 생각
```

다음 날인 2026-12-24에 이어 쓰면 파일 끝에 이렇게 붙습니다. 메모의 `date`나 마지막 날짜 제목이 오늘이면 제목 없이 내용만 붙습니다.

```markdown
### 2026-12-24 내용추가
- 듄
```

## 개인정보

Spindle은 네트워크에 접속하지 않으며 분석이나 이용 기록 수집도 하지 않습니다. 폴더 목록을 보여 주려고 찾은 보관함의 폴더 이름을 읽습니다. 메모는 고른 폴더에만 쓰고, 이어 쓸 때만 그 메모를 읽습니다. 그 밖에는 Obsidian 설정 파일과 Spindle 자신의 설정·초안만 씁니다. 보관함이 iCloud Drive, 문서, 데스크탑, 다운로드, 외장 볼륨, 네트워크 볼륨에 있으면 macOS가 접근을 물어볼 수 있습니다. 허용한 접근은 폴더 목록을 보여 주고 메모를 저장하는 데만 씁니다.

## 들어 있지 않은 기능

Spindle은 빠른 메모만을 위한 앱입니다. 이미지와 첨부 파일, 음성 입력, 메모 목록, 메모 내용 검색, 자동 업데이트, AI 기능은 들어 있지 않습니다. 폴더 검색(Cmd+O)은 폴더를 고르는 데만 씁니다.

Spindle은 Obsidian과 제휴하거나 관련이 없습니다. Obsidian 이름과 로고는 Obsidian의 상표입니다. 로고는 Obsidian을 여는 단추에만 쓰며, 이 프로젝트의 MIT 라이선스에 포함되지 않습니다.

## 소스에서 빌드

```sh
swift test
scripts/build-app.sh
```

`scripts/build-app.sh`는 `build/Spindle.app`을 만듭니다. `--universal`은 Apple silicon과 Intel용 유니버설 빌드, `--debug`는 디버그 빌드, `--version X.Y.Z`는 번들 버전 지정입니다. 전체 옵션은 `scripts/build-app.sh --help`에서 봅니다. `scripts/test.sh`는 테스트를 실행합니다.

키체인에 "Spindle Release" 인증서가 있으면 그것으로 서명하고, 없으면 ad-hoc 서명을 하며 경고를 보여 줍니다. 다른 인증서를 쓰려면 `SPINDLE_SIGN_IDENTITY`를 지정합니다. `scripts/make-identity.sh`는 "Spindle Release" 인증서를 만들고 암호화된 백업을 `~/.spindle-signing`에 둡니다.

릴리스를 준비하려면 아래를 실행합니다.

```sh
scripts/release.sh 0.1.0
```

테스트를 돌리고 `--require-identity`로 유니버설 빌드를 한 뒤 `dist/Spindle-0.1.0.zip`을 만들고 SHA-256을 출력하며, `packaging/homebrew/spindle.rb`에 버전과 sha256을 채웁니다. 게시는 하지 않고, 직접 실행할 게시 명령만 출력합니다.

## 삭제

먼저 Spindle을 종료합니다. 그다음 아래를 실행합니다.

```sh
brew uninstall --cask spindle
```

또는 `Applications`의 `Spindle.app`을 휴지통으로 옮깁니다. 설정과 초안까지 지우려면 `brew uninstall --zap --cask spindle`을 씁니다. 보관함의 메모는 지워지지 않습니다.

## 라이선스

MIT. [LICENSE](LICENSE)를 참고합니다.
