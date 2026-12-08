# Autopilot for Claude Code

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [**한국어**](README.ko.md)

**웹사이트:** [vobank.github.io/vobank-site](https://vobank.github.io/vobank-site/ko/index.html) — Claude Code용 Vobank 플러그인을 한곳에서

**Claude Code를 끌 때까지 일하는 시니어 엔지니어링 팀으로 바꿔 보세요.** Autopilot은 코드를 쓰기 전에 아키텍처를 설계하고, 검증된 수직 슬라이스 단위로 구축하며, 모든 변경마다 품질 게이트를 실행하고, 독립적인 리뷰어를 불러 작업을 철저히 점검하게 하고, 20분 만에 "완료!"라고 하지 않고 몇 시간이고 계속 일합니다.

> 아래에서 쓰는 용어가 둘 있습니다. **Bar** = '완성'의 정의로, 프로젝트에 대해 확인 가능한 기준을 적어 둔 목록입니다. **Stop hook** = Claude가 턴을 끝내려 할 때 실행되는 Claude Code hook으로, autopilot은 이를 이용해 Claude를 다시 작업으로 돌려보냅니다.

## 실행하기 전에

- **Git 안전.** autopilot은 새 브랜치 `autopilot/YYYYMMDD-HHMM`을 만들어 전환하고, *추적 중인* 파일의 커밋되지 않은 변경 사항을 "State before autopilot"으로 그 브랜치에 커밋하며, 시작 지점에 태그 `autopilot-start-YYYYMMDD-HHMM`을 붙입니다. 사용자의 기존 브랜치는 건드리지 않습니다. 그 이후는 모두 로컬 커밋뿐이며 절대 push하지 않습니다. `roll everything back`이라고 말하면 태그 시점으로 돌아갑니다. 저장소가 없으면 로컬에서 `git init`을 실행하고(홈 디렉터리나 파일 시스템 루트에서는 절대 실행하지 않음), `.gitignore`가 없으면 만들고, 프로젝트 파일을 시작점으로 커밋합니다(비밀 값은 추적되지 않음). git이 없으면 롤백 지점도 없습니다. `.claude/autopilot/`(그 상태)은 `.git/info/exclude`에 추가됩니다.
- **수정하는 설정.** `~/.claude/settings.json`: `statusLine`을 설정합니다(기존 항목은 저장되어 계속 표시됩니다). 그 상태 표시줄 스크립트는 `~/.claude/hooks/`에 복사됩니다. 프로젝트의 `.claude/settings.local.json`: `CLAUDE_CODE_STOP_HOOK_BLOCK_CAP`을 `"1000"`으로 설정합니다(이 프로젝트에만 적용). 프로젝트 공용 설정이 자체 `statusLine`을 정의한 경우에는 `statusLine`도 설정합니다. Claude Code가 권한을 물을 수 있습니다. 프로젝트 공용 `.claude/settings.json`은 절대 수정하지 않습니다. 전체 목록과 제거 방법은 [README.md](docs/guide.md#uninstall)를 참고하세요.
- **첫 실행.** 이 차단 상한 설정은 새 세션에만 적용되므로 첫 실행은 약 8라운드 후에 멈출 수 있습니다. `claude --continue`를 입력하면 이어서 진행됩니다.

## 설치

Claude Code에서:

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot@vobank
```

셸에서: `claude plugin marketplace add Vobank/claude-code-autopilot && claude plugin install autopilot@vobank`.

**2.2.x 이하에서 업데이트:** 이전에 작업한 프로젝트에서 처음 `enable autopilot`을 하면 한 번 거부됩니다. autopilot은 이 컴퓨터에서 시작할 때 직접 기록한 상태만 이어가기 때문입니다. 예전 `.claude/autopilot` 파일은 읽지 않고 `~/.claude/autopilot-untrusted/`로 옮기며, 되돌리는 명령을 보여 줍니다. 그 명령을 실행하고(처음부터 시작하려면 실행하지 말고) 다시 `enable autopilot`이라고 하세요.

### 사용해 보기

Claude Code에서 아무 프로젝트나 열고 다음과 같이 입력하세요:

```
enable autopilot for 1 hour
```

한 시간 뒤에 스스로 멈춥니다. 더 일찍 끝내려면 `turn off autopilot`이라고 말하세요(`stop`만 말하면 일시 중지만 됩니다).

선택 사항: `/plugin install autopilot-panel@vobank`는 채팅 옆에 실시간 패널을 추가합니다([panel/README.md](panel/README.md) 참조). `/plugin install autopilot-remote@vobank`는 휴대폰에서 실행을 확인하고 제어할 수 있는 작은 로컬 서버와 앱을 추가합니다([remote/README.md](remote/README.md) 참조).

**요구 사항:** Claude Code, bash(macOS/Linux에는 기본 포함, Windows는 [Git for Windows](https://git-scm.com/download/win)). git은 선택 사항입니다(롤백 지점). 한도 규칙에는 claude.ai Pro/Max 로그인이 필요하며, 그래야만 Claude Code가 한도 사용량을 알려 줍니다. macOS: 2.2.0 버전부터 지원(/bin/bash 3.2, [#2](https://github.com/Vobank/claude-code-autopilot/issues/2)).

## 사용법

| 입력할 말 | 동작 |
|---|---|
| `enable autopilot` · `/autopilot:autopilot` | 시작합니다. 로그가 있으면 중단한 지점부터 이어서 진행합니다 |
| `autopilot for 3 hours` · `autopilot until 8 am` | 마감 시간을 두고 시작합니다. 시간이 되면 훅이 끕니다 |
| Esc → `how much is left?` · `/autopilot:status` | 진행률(%), 남은 시간(범위), 남은 주요 작업, 사용자를 기다리는 항목, 한도를 보여 줍니다. 작업은 계속됩니다 |
| `turn off autopilot` · `/autopilot:stop` | `stop`만 말하면 일시 중지만 됩니다(다음 메시지가 재개합니다). 저장하고 커밋한 뒤 요약합니다: 완료한 일, 검토할 결정, 사용자를 기다리는 항목 |
| `roll everything back` | 잃게 될 내용을 보여 주고, 확인 후 `autopilot-start-…` 태그로 되돌립니다. 사용자의 브랜치는 건드리지 않습니다 |
| `remove autopilot completely` | 훅을 제거하고, 상태 표시줄을 복원하고, 관련 파일을 삭제합니다 |

실행 문구는 영어 그대로 사용합니다. "autopilot"이라는 단어가 반드시 필요합니다. 이 단어가 없는 표현("알아서 해줘")으로는 시작되지 않으므로, 실수로 끝없는 실행이 시작되는 일은 없습니다. autopilot이 승인을 기다리며 멈추지 않도록 Shift+Tab으로 권한 모드를 전환하세요.

## 실행 과정

1. **Discover:** 코드를 읽고, 빌드와 테스트를 실행하고, 비슷한 프로젝트 2~3개와 비교하고, 품질 게이트를 파악합니다.
2. **Bar:** 완성된 전문 제품에 대한 검증 가능한 기준 10~30개를 작성합니다.
3. **아키텍처:** 프로젝트 규모에 맞추며, 되돌리기 어려운 결정마다 ADR과 최소 두 가지 실제 대안을 둡니다.
4. **Pre-mortem:** 나온 답변은 모두 계획 항목이 됩니다.
5. **Walking skeleton** 다음에 **수직 슬라이스**. 각 슬라이스는 커밋 전에 Definition of Done을 충족해야 합니다.
6. 계획이 비었을 때와 몇 시간마다 **엄격한 리뷰**. 엄격한 리뷰가 연속 두 번 사소한 지적만 찾으면 autopilot이 스스로 꺼지고 그 사실을 솔직하게 알립니다.

모든 내용은 `.claude/autopilot/log.md`에 기록됩니다. 로그는 컨텍스트 압축 후에도 남아 있으며, 다음 실행은 여기서 이어집니다.

## 구독 한도

| 상황 | 동작 |
|---|---|
| 5시간 한도 ≥ 70% | 시작하지 않습니다. 작업 중 넘으면 현재 변경을 마무리하거나 되돌리고, 커밋하고, 초기화 시각을 알려 줍니다 |
| 주간 한도 ≥ 70% | 먼저 물어봅니다. `yes-yes-yes`(대소문자, 공백, 하이픈은 무관)라고 답해야만 한 번의 실행에 한해 허용됩니다 |
| 일요일이거나 주간 초기화까지 24시간 미만 | 주간 규칙이 적용되지 않습니다 |
| 한도 데이터 없음(API 키 로그인, 세션 시작 직후) | 한도 규칙이 비활성화되며, autopilot이 시작할 때 그렇게 알립니다 |

## 설정

선택 사항인 `~/.claude/autopilot.conf`(기본값 표시):

| 이름 | 기본값 | 의미 |
|---|---|---|
| `five_hour_limit` | `70` | 5시간 한도 임계값(%). `0`이면 규칙 비활성화 |
| `weekly_limit` | `70` | 주간 한도 임계값(%). `0`이면 규칙 비활성화 |
| `weekly_free_days` | `7` | 주간 규칙을 적용하지 않는 요일. 1 = 월 … 7 = 일, 공백으로 구분. 비어 있으면 없음 |
| `idle_limit` | `3` | autopilot이 꺼지기 전까지 진행 없이 허용되는 정지 시도 횟수. `0`이면 비활성화 |
| `stale_minutes` | `30` | 소유 세션이 이 시간(분) 동안 무응답이면 사라진 것으로 간주되어, 새로운 "enable autopilot"이 인계받을 수 있습니다. `0` = 인계 없음 |
| `lang` | `en` | 패널 언어(13개 코드: `en` `ru` `zh-CN` `es` `pt-BR` `de` `fr` `it` `ja` `ko` `tr` `pl` `uk`; 별칭 `zh`, `pt`); 상태 표시줄은 `en`, `ru`만 |

## 안전

- **되돌릴 수 없는 일은 하지 않습니다.** push, 배포, 프로젝트 밖 삭제, 구매, 메시지 전송을 하지 않습니다. 이런 단계는 로그의 "Waiting for you"에 기록됩니다.
- **롤백과 브랜치.** Autopilot은 먼저 `autopilot/YYYYMMDD-HHMM` 브랜치를 만들고, *추적되는* 파일의 커밋되지 않은 변경을 "State before autopilot"으로 그곳에 커밋한 뒤 `autopilot-start-…` 태그를 붙입니다. 원래 브랜치는 건드리지 않습니다. 이후 각 단계는 변경한 파일만 담은 별도의 로컬 커밋입니다(`git add -A`는 절대 사용하지 않음).
- **실제 자격 증명은 쓰지 않습니다.** 실제 계정, API 키, 유료 API, 운영 시스템을 사용하지 않으며 전역으로는 아무것도 설치하지 않습니다. 오래 걸리는 무인 실행에는 컨테이너나 VM이 가장 안전합니다.
- **정직성.** 테스트나 게이트를 약화하거나, 검증 없이 체크하거나, 진행률을 부풀리는 일은 명시적으로 금지됩니다.
- **공회전 방지.** 진행 없는 정지 시도가 3번 연속되면 autopilot이 꺼집니다.

전체 문서: [README.md(영어)](README.md).
