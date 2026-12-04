<p align="center">
  <img src=".github/assets/token-jar-banner.jpg" alt="Token Jar — Your AI limits. One quiet place." width="100%">
</p>

<p align="center">
  <strong>AI 사용량은 한곳에. 집중은 하던 일에.</strong><br>
  Codex · Claude · Grok · Cursor · Doubao · Antigravity를 위한 가벼운 macOS 메뉴 막대 앱
</p>

<p align="center">
  <a href="https://github.com/nahwan-kim/token-jar/actions/workflows/ci.yml"><img src="https://github.com/nahwan-kim/token-jar/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-173F35" alt="macOS 14 이상">
  <img src="https://img.shields.io/badge/Swift-6-F05138" alt="Swift 6">
  <img src="https://img.shields.io/badge/languages-한국어%20%2F%20English-00856F" alt="한국어 및 영어 지원">
</p>

<p align="center">
  <a href="#시작하기">시작하기</a> ·
  <a href="#지원하는-서비스">지원 서비스</a> ·
  <a href="#소스에서-빌드">직접 빌드</a> ·
  <a href="#개발과-기여">기여하기</a>
</p>

---

## 적게 열고, 한눈에 확인하세요

토큰 항아리(Token Jar)는 여러 AI 도구의 사용량과 한도, 초기화 시점을 한곳에 모읍니다. 서비스마다 대시보드를 열거나 계정을 번갈아 확인할 필요 없이, 메뉴 막대에서 상태를 보고 별도 사용량 창에서 자세히 살펴보세요.

- **메뉴 막대에 필요한 숫자만** — 서비스 표시 여부, 순서, 대표 한도를 설정합니다. 체크를 끈 서비스는 메뉴 막대와 사용량 창에서 모두 숨기고 사용량도 조회하지 않으며, 다시 켜면 바로 한 번 조회합니다. ‘% 기호 표시’를 끄면 `63%` 대신 `63`으로 보이며, 상세 화면과 접근성 읽기의 퍼센트 정보는 유지합니다. 대표 한도가 5시간 창이면 리셋 1시간 전부터, 주간 창이면 24시간 전부터 값 옆에 작은 모래시계가 붙어 남은 한도를 먼저 쓰라고 알려 줍니다. 남은 양이 0%면 표시하지 않습니다.
- **서비스가 제공한 값 그대로** — 사용량·잔여량의 방향을 구분하고, 제공되지 않은 값은 추정하지 않습니다.
- **계정별 확인** — Codex(`~/.codex`, `CODEX_HOME`, `~/.codex-*`), Claude(기본 로그인, `CLAUDE_CONFIG_DIR`, `~/.claude-*`), Grok(`~/.grok/auth.json`의 로그인 항목마다), Antigravity(기본 로그인, `~/.agy-*`)에 로그인된 계정을 찾아 이메일로 구분해 따로 표시합니다. Antigravity는 이메일을 알 수 없어 ‘기본’과 폴더 이름으로 구분합니다. 같은 계정이 두 곳에 있으면 한 번만 보여 주고, 사라진 계정은 다음 확인에서 빠집니다. 메뉴 막대의 표시·순서·대표 한도 설정은 계정마다 적용됩니다. Codex·Claude·Antigravity 계정이 둘 이상이면 설정에서 계정마다 끌 수 있고, 끈 계정은 표시하지 않으며 사용량도 조회하지 않습니다(마지막으로 켜진 계정 하나는 끌 수 없음). 계정 줄의 위·아래 화살표로 계정 순서를 바꿀 수 있고, 사용량 창의 계정 카드와 메뉴 막대 값이 그 순서를 따릅니다. 순서만 바뀌며 로그인은 그대로입니다.
- **계정 추가·삭제** — 설정의 Codex·Claude·Antigravity 아래 ‘계정 추가…’에 이름(영문 소문자·숫자·`-`·`_`)을 넣으면 `~/.codex-<이름>`, `~/.claude-<이름>` 또는 `~/.agy-<이름>` 폴더로 터미널에서 공식 CLI 로그인(`codex login`을 파일 저장소로, `claude auth login`, 그 폴더를 `HOME`으로 둔 `agy`)을 엽니다. 로그인이 끝나면 계정이 자동으로 나타나며, Token Jar는 비밀번호나 토큰을 다루지 않습니다. 브라우저에 이미 로그인된 계정으로 진행돼 목록에 있는 계정과 같아지면 한 번만 표시하고 그 사실을 설정에 알려 줍니다. 다른 계정을 쓰려면 브라우저에서 로그아웃한 뒤 같은 이름으로 다시 추가하면 로그인을 다시 엽니다. Antigravity는 토큰을 읽지 않으므로 같은 Google 계정이 두 폴더에 로그인돼 있어도 가려내지 못하고 둘 다 표시합니다. 이렇게 이름 붙은 폴더의 계정은 ‘계정 삭제’로 목록에서 뺄 수 있습니다. 삭제는 로그인 파일·키체인을 건드리지 않고 표시와 조회만 멈추며, 같은 이름으로 다시 추가하면 로그인 없이 바로 돌아옵니다. 남은 계정은 하나여도 목록에 그대로 보입니다. 기본 로그인과 `CODEX_HOME`·`CLAUDE_CONFIG_DIR` 계정, 마지막으로 켜진 계정은 삭제할 수 없습니다.
- **결과에 맞춘 자동 확인** — 서비스마다 다음 확인 시각을 따로 잡습니다. 성공하면 5분 뒤, 일시 오류면 60초 뒤(연속 실패 시 5분까지 두 배씩), 429면 `Retry-After`와 60초 중 늦은 시각, 인증 조치가 필요하면 60초마다 조용히 다시 읽습니다. Mac이 잠자는 동안에는 확인하지 않고, 깨어나면 네트워크가 연결될 때까지(최대 30초) 기다립니다. 네트워크가 끊겼다 돌아오면 그 때문에 오래된 서비스를 바로 다시 확인합니다. 사용량 창이나 메뉴를 열면 마지막 성공이 1분보다 오래된 서비스를 확인합니다. 수동 새로고침은 서비스별로 마지막 확인 시작 후 30초 안이면 현재 상태를 그대로 씁니다. 동시에 두 서비스까지 확인하며 하나가 끝나면 바로 다음을 시작합니다. Claude는 시작·깨어남·주기·수동을 가리지 않고 매 수집을 원본 자격 증명의 조용한 재읽기로 시작하고, 만료·거부된 토큰이면 그 수집 안에서만 계정당 제한된 Claude Code `/usage` 소유자 갱신을 최대 한 번 시도합니다. macOS 키체인 승인창은 어떤 경우에도 뜨지 않습니다. 진행 상태를 화면에 표시하며, 실패하면 앱 실행 중 마지막 성공 값과 오류 상태를 구분합니다.
- **한국어와 English** — 설정에서 바로 전환합니다.
- **로그인 시 자동 실행 선택** — 설정에서 ‘로그인 시 실행’을 직접 켜거나 끌 수 있습니다. macOS 승인이 필요하면 시스템 설정에서 허용하며, 기본값은 꺼짐입니다.
- **네이티브 macOS 앱** — SwiftUI 기반. Dock 아이콘과 내장 브라우저 없이 동작하며, Sparkle 업데이트 창에서 새 버전을 내려받아 설치·재시작할 수 있습니다.

## 시작하기

**요구 사항:** macOS 14 Sonoma 이상, 사용할 서비스의 공식 앱 또는 CLI와 유효한 로그인 세션.

[GitHub Releases](https://github.com/nahwan-kim/token-jar/releases)에서 **미공증 프리릴리즈** ZIP을 받을 수 있습니다. Apple Silicon과 Intel을 함께 지원하는 Universal 빌드이며, **Developer ID 서명과 Apple 공증 없이 ad-hoc 서명으로 배포**합니다. Apple이 개발자 신원이나 앱을 확인한 배포물이 아닙니다.

1. 릴리즈의 ZIP과 `SHA256SUMS`를 내려받고, 터미널에서 `shasum -a 256 -c SHA256SUMS`로 무결성을 확인합니다.
2. ZIP을 풀고 `Token Jar.app`을 Applications 폴더로 옮깁니다.
3. 처음 실행할 때 차단되면 출처와 체크섬을 확인한 뒤 **시스템 설정 → 개인정보 보호 및 보안 → 그래도 열기**에서 이 앱만 허용합니다. 회사 관리 정책이나 macOS 버전에 따라 허용되지 않을 수 있습니다. 악성 소프트웨어 경고가 나오면 실행하지 마세요.

Gatekeeper 전체 비활성화나 quarantine 속성 제거는 필요하지 않습니다. 체크섬은 다운로드 무결성 확인용이며 개발자 신원 인증을 대신하지 않습니다. 새 버전은 자동으로 확인하며 설정에서 자동 확인을 끄거나 직접 확인할 수 있습니다. **업데이트 창에서 승인하면 서명된 새 버전을 다운로드·설치하고 재시작합니다.** 자동 설치는 하지 않습니다. 기존 v0.1.3 이하 사용자는 앱 내 설치 기능이 포함된 버전을 한 번 수동 설치해야 합니다. Homebrew 패키지는 제공하지 않으며 이전 버전은 교체 검증이 끝날 때까지 보관하세요.

초기 프리릴리즈는 모든 서비스의 최종 라이브 검증, Intel 실기기 및 깨끗한 macOS 14 호스트 검증을 완료했다는 뜻이 아닙니다. 버전별 검증 범위와 알려진 제한은 릴리즈 노트를 확인하세요.

1. 사용할 서비스의 공식 앱이나 CLI에 먼저 로그인합니다.
2. Token Jar를 실행하고 메뉴 막대에서 사용량 창을 엽니다.
3. 설정에서 표시할 서비스와 대표 한도를 선택합니다.
4. 필요하면 설정의 ‘로그인 시 실행’을 켜고 macOS 시스템 설정에서 승인을 완료합니다. 이 옵션은 기본으로 꺼져 있습니다.

Token Jar 자체 계정은 필요하지 않습니다. Claude의 모든 수집(시작·깨어남·주기 자동 확인과 수동 새로고침)은 먼저 원본 저장소를 승인창 없이 다시 읽습니다. 키체인 항목은 `/usr/bin/security find-generic-password -s <서비스> -a <사용자> -w`로 읽습니다(제한 시간 5초, 시간 초과·취소 시 프로세스 종료). Claude Code는 이 도구로 항목을 쓰기 때문에 항목의 접근 목록(`apple-tool:` 파티션)이 이미 `security`를 신뢰하므로, **macOS 키체인 승인창은 뜨지 않으며** Claude Code가 토큰을 갱신하며 항목을 다시 써도 접근 권한이 풀리지 않습니다. 만료되거나 거부된 자격 증명은 해당 수집에 한해 계정당 Claude Code CLI `/usage`를 최대 한 번 제한적으로 실행해 소유자 갱신을 시도하고 다시 읽습니다. 그래도 쓸 수 없으면 `claude.session.refresh-required`로 보고하며 Claude Code CLI를 한 번 실행하라는 안내를 표시합니다. 키체인을 읽지 못하는 경우(화면 잠금, 시간 초과, `security` 비정상 종료)는 마지막 성공 값을 오래된 상태로 유지하고 다음 주기에 다시 시도합니다. 로그인이 없거나 폐기된 경우에는 `claude auth login`으로 Claude Code CLI에 다시 로그인해야 하며, 웹이나 Claude Desktop 로그인으로 대체되지 않습니다. Grok은 승인된 범위에서 만료 직전 OAuth 세션을 자동 갱신합니다.

## 지원하는 서비스

| 서비스 | 읽는 데이터 | 준비 사항 |
| --- | --- | --- |
| **Codex** | 공식 `codex app-server`의 구독 사용량 한도 | Codex CLI 로그인. 기본 `~/.codex`, 그리고 `auth.json`이 있는 `CODEX_HOME`·`~/.codex-*` |
| **Claude** | Claude Code OAuth 세션으로 조회한 라이브 사용량과 프로모션 리셋권 잔여 수량·만료일 | `user:profile` 범위와 유효한 만료 시각이 있는 Claude Code 로그인(기본, `CLAUDE_CONFIG_DIR`, `~/.claude-*`) |
| **Grok** | Grok CLI 세션으로 조회한 SuperGrok 크레딧 (세션 만료 시 설치된 Grok CLI가 스스로 갱신하도록 `grok models`를 수집당 한 번 실행, 프록시 우선, 사용량 누락 시 동일 세션 bearer의 제한된 billing fallback) | Grok CLI 설치·로그인 및 `~/.grok/auth.json` |
| **Cursor** | Cursor 로컬 세션으로 조회한 계정 사용량 요약 | Cursor 앱 로그인 |
| **Doubao** | 공식 `arkcli usage plan --format json`의 플랜 한도 | `arkcli` 설치 및 유효한 SSO 로그인 |
| **Antigravity** | 공식 Antigravity CLI `agy -p /usage`의 Gemini·Claude/GPT 5시간·주간 한도와 별도의 Gemini 4 Argon 주간 한도 | `agy` 설치(`~/.local/bin/agy` 등) 및 로그인. 기본 로그인(키체인)과, 로그인 파일이 있는 `~/.agy-*` |

Claude는 웹·데스크톱 앱과 별개인 **Claude Code 로그인**을 사용합니다. 로그인이 여러 개면(`CLAUDE_CONFIG_DIR`, `~/.claude-*`) 각 디렉터리의 `Claude Code-credentials-<디렉터리 경로 SHA-256 앞 8자리>` 키체인 항목 또는 `<디렉터리>/.credentials.json`을 계정으로 보고, 이메일은 그 디렉터리의 `.claude.json`에서 가져옵니다. 아래의 갱신 한도(CLI 실행 1회)는 계정마다 따로 적용되며, 해당 계정의 갱신에는 `CLAUDE_CONFIG_DIR`을 넘겨 그 로그인만 갱신하게 합니다. 모든 Claude 수집은 정확한 원본 파일을 먼저, 파일에 쓸 수 있는 세션이 없으면 정확한 키체인 계정을 비대화형으로 다시 읽는 것으로 시작합니다. 바뀐 유효 토큰이 있으면 채택하고, 토큰 만료가 60초 이내이거나 사용량 API가 HTTP 401을 반환하는 등 갱신이 필요한 경우 해당 수집에 한 번뿐인 소유자 갱신 기회를 사용합니다. HTTP 403은 갱신을 시작하지 않습니다. 갱신 뒤에도 세션을 쓸 수 없으면 마지막 성공 값을 오래된 상태로 유지하고 ‘Claude Code CLI를 한 번 실행하면 갱신됨’(`RecoveryAction.runSourceCLI`)을 표시합니다.

모든 Claude 수집(시작·깨어남·주기·수동)은 Claude 복구 권한(`allowsClaudeRecovery`)을 가지며, `isUserInitiated`는 수동 시작 여부만 그대로 나타냅니다. 키체인 항목은 `/usr/bin/security find-generic-password -s <서비스> -a <사용자> -w`로만 읽습니다. 제한 시간은 5초이고, 시간 초과나 취소 시 프로세스를 종료하며 늦은 결과는 버립니다. 종료 코드 44(항목 없음)는 저장소에 세션이 없는 것으로 보고, 그 밖의 비정상 종료·시간 초과·실행 실패는 키체인 읽기 오류로 보고해 마지막 성공 값을 유지한 채 주기에 따라 다시 시도합니다. 화면 잠금 중에는 읽지 않습니다. 항목의 접근 목록이 `security`를 신뢰하지 않는다면 이 도구는 승인창을 기다리다가 5초 제한 시간에 종료됩니다. 만료·거부된 자격 증명을 위한 제한된 Claude Code `/usage` 소유자 실행은 한 수집에서 계정당 최대 한 번뿐이며, 실패하면 추가 CLI 실행 반복을 만들지 않습니다. UI는 갱신 진행 표시를 제공하며 내부 단계를 추정해 표시하지는 않습니다.

Token Jar는 정확한 Claude Code 파일·현재 macOS 사용자 키체인 계정의 `claudeAiOauth`만 읽고 MCP 토큰은 사용하지 않습니다. 토큰 갱신·저장·잠금은 Claude Code가 담당하며 Token Jar는 토큰을 POST·수정·복사·저장·캐시하지 않습니다. macOS 인증을 우회하거나 브라우저 로그인·승인 절차를 자동화하지 않습니다. 복구 실행은 고정된 실행 파일·빈 작업공간·제한 시간·안전 인자로 제한되고 Claude Code의 공식 소유자 잠금만 사용합니다.

2026-09-18 자동 복구 변경은 패키지 테스트 **212개/12개 스위트 3회 연속**, 릴리즈 도구 테스트 13개, Provider I/O 감사, 91개 한영 현지화 키·manifest·plist·Swift 구문 검사를 통과했습니다. 소스 CI, Universal 빌드, 서명 ZIP 감사와 시작 smoke, 공개 ZIP·체크섬·서명 피드 재다운로드 검증을 마치고 [v0.1.13](https://github.com/nahwan-kim/token-jar/releases/tag/v0.1.13)을 게시했습니다. 앱·UI 자동화 테스트는 사용자 요청으로 제외했으며 **실제 Claude 토큰 회전과 Sparkle 설치·재실행은 미검증**입니다. 이후 키체인 읽기를 `/usr/bin/security` 방식으로 바꾸면서 네이티브 키체인 호출·승인창·6시간 거부 제한·전용 복구 버튼은 제거되었으며, 이 문단의 수치는 그 이전 리비전의 결과입니다. 상세 검증과 lab 서명 절차는 [Distribution.md](TokenTankApp/Distribution/Distribution.md)와 [SecurityReview.md](TokenTankApp/Distribution/SecurityReview.md)를 참고하세요.

> **연동 범위에 주의하세요.** 모든 서비스가 안정적인 공개 사용량 API를 제공하지는 않습니다. Claude OAuth와 Grok·Cursor·Antigravity의 연동은 제공자 변경에 영향을 받을 수 있습니다. 세션·응답 형식이 달라지거나 승인된 경계를 벗어나면 데이터를 만들거나 다른 출처로 대체하지 않고 오류를 표시합니다. API 과금 전체를 합산하는 비용 관리 도구는 아닙니다.

정확한 경로, 조회 방식, 알려진 제한과 검증 상태는 [ProviderSources.json](TokenTankApp/Distribution/ProviderSources.json)에 기록되어 있습니다.

Claude 리셋권은 사용량과 같은 OAuth 세션의 읽기 전용 조회로 표시합니다. Claude 칸은 Codex처럼 **1열에 사용량, 2열에 그 한도의 리셋권**을 두며, 주간 줄 옆에 주간 초기화, Fable 줄 옆에 Fable 초기화를 놓습니다. 5시간 한도는 서버가 내려주는 계정에서만 주간 줄 위에 표시하고, 5시간 한도가 없는 계정에서는 줄이 생기지 않습니다. 같은 요금제라도 계정에 따라 5시간 한도가 있거나 없습니다. 리셋권의 `clears`에 `seven_day`가 없고 다른 한도만 있으면 Fable 초기화로, 그 밖에는 주간 초기화로 나눕니다. 주간 수량은 서버가 제공한 `resets_left` 합계에서 Fable 초기화 수량을 뺀 값이며, 시작·만료 시각으로 로컬에서 다시 계산해 0으로 만들지 않습니다. 만료일은 각 칸의 잔여 리셋권 중 가장 가까운 미래 날짜를 로컬 시간으로 표시합니다. 조회 실패·미제공·자격 제한의 빈 응답은 주간 칸에 `—`로 표시하고, Fable 초기화가 없으면 Fable 줄의 2열은 비워 둡니다. 명시적인 잔여 0 또는 자격이 확인된 빈 목록만 0으로 표시합니다. 리셋권 조회가 실패해도 정상 조회된 사용량은 유지하며, 리셋권을 사용하는 기능은 제공하지 않습니다.

리셋권은 계정마다 최대 30분에 한 번 서버의 최신 `resets_left`를 조회하고(HTTP 로컬·원격 캐시 재사용은 요청하지 않음), 그 사이의 수집은 앱 메모리에 둔 직전 결과를 씁니다. 조회에 실패하면 직전 결과를 유지하고 다음 수집에서 다시 조회합니다. 만료일이 지난 리셋권은 표시에서 빼고 남은 리셋권으로 수량을 다시 계산합니다. 갱신 중·수집 실패·인증 오류 상태에서는 리셋권 수량과 만료일을 숨기고 `—`로 표시합니다. 실시간 서버 푸시 방식은 아닙니다.

0.1.15까지의 리셋권 조회에는 공식 사용량 조회와 다른 User-Agent를 보내 서버가 `surface` 제한으로 빈 목록을 반환하는 결함이 있었습니다. 현재 소스는 공식 사용량 조회 헤더로 수정했으며, 실제 계정에서 잔여 1개와 만료일을 읽어오는 것까지 검증했습니다. 이 소스 검증은 기존 설치 앱이 이미 교체되었다는 뜻은 아닙니다.

Antigravity 계정 카드는 Gemini와 Claude/GPT 모델 묶음마다 5시간 한도와 주간 한도를 한 줄에 나란히 놓습니다. 묶음 이름은 왼쪽 칸에만 적어 "Gemini 5시간 | 주간"처럼 보이고, 주간 한도 하나뿐인 Gemini 4 Argon은 한 줄을 다 씁니다.

## 내 계정은 원래 있던 곳에

- 공식 도구가 소유한 인증 저장소는 원칙적으로 읽기 전용입니다. Claude 저장소는 정확히 읽기만 하며 Token Jar가 토큰을 직접 POST·수정·복사·저장·캐시하지 않습니다. 키체인 항목은 `/usr/bin/security find-generic-password … -w`(5초 제한)로 읽고 접근 목록은 바꾸지 않습니다. 모든 시작·주기·수동 Claude 수집은 조용한 재읽기 후 필요할 때 수집당 계정별 최대 한 번의 제한된 Claude Code 소유자 `/usage`를 허용합니다.
- Grok도 읽기 전용입니다. Token Jar는 `~/.grok/auth.json`을 읽기만 하고 토큰을 갱신 요청(POST)하거나 파일에 쓰지 않습니다. 액세스 토큰 만료가 60초 이내이거나 첫 크레딧 프록시 요청이 401/403이면, 설치된 Grok CLI를 고정 경로·빈 작업 디렉터리·30초 제한·출력 상한으로 수집당 한 번 `grok models` 실행해 CLI가 자기 잠금 아래에서 직접 갱신하게 한 뒤 파일을 다시 읽습니다. 그래도 만료 상태면 ‘Grok CLI를 한 번 실행하면 갱신됨’을 표시하고 다음 확인에서 다시 읽습니다. 브라우저 쿠키·수동 토큰 UI·Management API·Keychain 토큰 캐시를 사용하지 않습니다.
- Antigravity도 공식 CLI에 맡깁니다. Token Jar는 설치된 `agy`를 고정 경로·빈 임시 작업 디렉터리·30초 제한·출력 상한으로 실행해 모델을 부르지 않는 읽기 전용 `/usage` 결과만 읽습니다. 로그인 토큰은 `agy`가 로그인 키체인에 두고 직접 갱신하며, Token Jar는 그 키체인 항목의 속성(수정 시각)만 확인하고 토큰은 읽지 않습니다. 항목이 없으면 `agy`를 실행하지 않고 로그인 안내만 표시합니다. `agy`는 `PATH`에서 찾은 `open`으로 브라우저를 열기 때문에, Token Jar는 `PATH`에서 `/usr/bin`을 빼고 실행합니다. 그래서 `agy` 1.5.20에서는 갱신에 실패해도 브라우저 로그인 창이 뜨지 않습니다. `agy`가 브라우저를 여는 방식을 바꾸면 다시 뜰 수 있습니다. `agy`가 로그인을 요구하면 ‘터미널에서 agy를 실행해 로그인한 뒤 새로고침’을 표시하고, 키체인 항목이 바뀌거나 15분이 지날 때까지 다시 실행하지 않습니다. 잠깐의 네트워크 문제로 실패했다면 15분 뒤 저절로 회복됩니다. Token Jar는 Antigravity에 직접 요청을 보내지 않습니다. 추가 계정은 `agy`가 홈 폴더(`HOME`)로 쓰는 `~/.agy-<이름>` 폴더이고, 그 안의 로그인 파일(`.gemini/antigravity-cli/antigravity-oauth-token`)에 `agy`가 로그인을 저장합니다. Token Jar는 이 파일이 있는지와 수정 시각만 확인하고(폴더를 따라갈 때 심볼릭 링크는 따르지 않음) 내용은 열지 않으며, 그 계정의 `agy`만 `HOME=~/.agy-<이름>`으로 실행합니다. 이 폴더에는 로그인 키체인이 없어서, `agy`가 갱신한 로그인을 키체인에 저장하려 하면 macOS가 ‘키체인 발견할 수 없음’ 창을 띄웁니다. 그래서 추가 계정은 `AGY_CLI_FORCE_FILE_TOKEN_STORAGE=1`을 함께 넘겨 로그인 파일에만 저장하게 합니다. 로그인 요구로 멈추는 15분도 계정마다 따로 적용됩니다. 새 폴더는 설정의 ‘계정 추가…’로 만들거나, GUI 터미널에서 `mkdir -m 700 ~/.agy-<이름> && AGY_CLI_FORCE_FILE_TOKEN_STORAGE=1 HOME=~/.agy-<이름> ~/.local/bin/agy`를 실행해 브라우저 로그인을 마친 뒤 `agy`를 종료하면 됩니다.
- 사용량 스냅샷은 메모리에만 유지합니다. Claude 프로필(토큰이 바뀔 때만 재조회)과 리셋권(30분마다 재조회) 결과도 앱 실행 중 메모리에만 두며 디스크나 키체인에 저장하지 않습니다. 표시 설정은 로컬에 저장합니다.
- Codex와 Doubao는 허용된 공식 CLI를 실행합니다. 공식 CLI 자체의 세션 관리는 해당 도구가 담당합니다. Codex 홈이 둘 이상이면 같은 계정을 한 번만 조회하기 위해 각 `auth.json`의 계정 식별 클레임만 읽고, 토큰은 보관하거나 사용하지 않습니다.
- 네트워크 조회가 필요한 서비스는 해당 제공자에 직접 요청합니다. 완전한 오프라인 앱은 아닙니다.
- 업데이트는 GitHub의 서명된 피드와 릴리즈 파일을 사용합니다. 계정·사용량·인증 정보를 보내지 않지만 GitHub/CDN에는 IP 주소 등 연결 정보가 전달됩니다. 업데이트 확인 설정과 다운로드 캐시는 Sparkle가 앱 전용으로 관리합니다.

세부 보안 경계와 배포 전 검토 항목은 [SecurityReview.md](TokenTankApp/Distribution/SecurityReview.md)를 참고하세요. 이 문서는 검토 기록과 체크리스트이며, 독립 보안 감사 인증을 의미하지 않습니다.

## 소스에서 빌드

Xcode 16.2 이상과 Swift 6 도구 체인이 필요합니다.

```sh
git clone https://github.com/nahwan-kim/token-jar.git
cd token-jar
open TokenTank.xcodeproj
```

Xcode에서 **TokenTank** scheme과 **My Mac**을 선택하고, 앱 타깃의 **Signing & Capabilities → Team**을 본인의 개발 팀으로 변경한 뒤 실행합니다. 프로젝트에 들어 있는 팀 ID는 기여자의 서명 설정이 아닙니다.

서명 없이 컴파일만 확인하려면:

```sh
xcodebuild \
  -project TokenTank.xcodeproj \
  -scheme TokenTank \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -derivedDataPath /tmp/token-jar-build \
  ARCHS='arm64 x86_64' \
  ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO \
  build
```

결과는 `/tmp/token-jar-build/Build/Products/Release/Token Jar.app`입니다. **이 명령은 배포용 서명·공증을 수행하지 않습니다.** 공개 배포 절차는 [Distribution.md](TokenTankApp/Distribution/Distribution.md)를 따릅니다. Gatekeeper나 시스템 보안 기능을 끄는 설치 방법은 제공하지 않습니다.

## 개발과 기여

```sh
# Core 및 서비스 어댑터 테스트
swift test --package-path Packages/TokenTankCore

# 서비스별 파일·프로세스·네트워크 접근 경계 검사
bash Scripts/audit-provider-io.sh

# 릴리즈 도구의 경계·정책 회귀 검사
python3 Scripts/test-release-tools.py
```

2026-09-18부터 기본 로컬·CI QA는 **Xcode 앱 단위 테스트와 UI 자동화 테스트를 제외**합니다. 기존 테스트 소스는 유지하지만 이를 실행한 것으로 보고하지 않습니다. 패키지 회귀 테스트(릴리즈 전 3회), Swift 구문 검사, 한영 현지화·manifest·plist 검증, Provider I/O 감사, 릴리즈 도구 테스트와 변경 사항 검토를 수행합니다. 실제 앱·인증 QA는 가능한 환경에서 별도로 수행하고 미검증 범위를 명시합니다.

Xcode 없이 Command Line Tools만 설치된 이 개발 호스트에서 `TestingMacros`를 찾지 못하면 설치된 플러그인을 명시합니다. 테스트를 생략하거나 오류를 무시하는 옵션이 아닙니다.

```sh
swift test --package-path Packages/TokenTankCore \
  -Xswiftc -load-plugin-library \
  -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib
```

**자동화 테스트 제외는 앱 빌드·서명 검사 제외가 아닙니다.** CI의 macOS 러너는 Universal Release 빌드와 payload 감사를 계속 수행합니다. 릴리즈는 깨끗한 커밋의 빌드, 정상 GitHub 인증, 운영자 키체인의 Sparkle 서명 키, ZIP·체크섬·서명된 피드의 원격 검증이 필요합니다. 전체 CI 정의는 [ci.yml](.github/workflows/ci.yml), 게시 절차는 [Distribution.md](TokenTankApp/Distribution/Distribution.md)를 따릅니다.

```text
TokenTankApp/            SwiftUI 앱, 설정, 리소스
Packages/TokenTankCore/  도메인 모델, 수집 런타임, 서비스 어댑터와 테스트
TokenTankTests/         앱 모델 테스트
TokenTankUITests/       UI 및 접근성 테스트
Scripts/               접근 경계 검사와 유휴 성능 측정
```

버그 제보에는 macOS·앱·공식 CLI 버전과 재현 순서를 적어 주세요. **토큰, 쿠키, 이메일 주소, 실제 인증 파일과 원본 API 응답은 올리지 마세요.** 서비스 연동 변경에는 개인정보를 제거한 fixture와 실패 상황 테스트를 함께 추가해 주세요.

## About

Token Jar is a native macOS menu bar app for checking AI usage limits across Codex, Claude, Grok, Cursor, Doubao, and Antigravity. It keeps provider-specific quotas separate, supports English and Korean, and uses existing official app or CLI sessions rather than introducing another account. Extra Codex, Claude, and Antigravity accounts live in `~/.codex-<name>`, `~/.claude-<name>`, and `~/.agy-<name>` folders. An Antigravity folder is the home directory agy keeps that sign-in in: add it in Settings, or run `mkdir -m 700 ~/.agy-<name> && AGY_CLI_FORCE_FILE_TOKEN_STORAGE=1 HOME=~/.agy-<name> ~/.local/bin/agy` in a GUI terminal, finish the browser sign-in, and quit agy. The variable keeps agy from looking for a login keychain the folder does not have. Token Jar checks only that sign-in file's existence and date and never reads it.
In Settings, “Launch at Login” is off by default; enable it explicitly and approve it in macOS System Settings when prompted.

Provider names and logos belong to their respective owners. Token Jar is an independent project and is not endorsed by those providers. [CodexBar at `5e119a9ad76e3453058dab323f98e480f478d049`](https://github.com/steipete/CodexBar/commit/5e119a9ad76e3453058dab323f98e480f478d049) is pinned as the delegated-coordinator policy reference, and [OpenUsage at `56378e5765f85d38ff413036fd984afe3d4664e4`](https://github.com/robinebers/openusage/commit/56378e5765f85d38ff413036fd984afe3d4664e4) as the read-only comparison; neither is a runtime dependency. The README banner was generated with GPT Image 2 through ima2 using the app icon as a visual reference.

## 라이선스

[MIT License](LICENSE). 자유롭게 사용·수정·재배포할 수 있습니다. 포함된 브랜드 아이콘의 라이선스와 상표 고지는 [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES)를 참고하세요.
