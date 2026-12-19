# Autopilot for Claude Code

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [**한국어**](README.ko.md)

**웹사이트:** [vobank.github.io/vobank-site](https://vobank.github.io/vobank-site/ko/index.html) — Claude Code용 Vobank 플러그인을 한곳에서

**Claude Code가 당신이 끌 때까지 프로젝트에서 계속 일하게 합니다.**
Autopilot은 코드를 쓰기 전에 아키텍처를 먼저 설계하고, 검증된 수직 슬라이스 단위로 구현하며,
변경할 때마다 품질 게이트를 실행하고, 독립된 리뷰어를 불러 작업을 샅샅이 파헤치게 하며,
20분 만에 "완료!"를 외치지 않고 몇 시간이고 계속 작업합니다.

[어떻게 만들었나](docs/how-it-was-built.md) (영어): 누가 무엇을 했고 무엇이 잘못됐는지.

https://github.com/user-attachments/assets/1572c118-cd64-4423-b9dd-48fb04c12352

```
> enable autopilot
Autopilot is on. To pause: Esc, then "stop". To switch off: "turn off autopilot". To ask how much is left: Esc and ask.

  ● Discover   read code, ran tests: 3 failing, no CI, no lint config
  ● Bar        22 criteria for a finished product (benchmarked against 3 similar projects)
  ● Architect  docs/architecture.md · ADR 0001 storage: SQLite vs JSON files · ADR 0002 CLI framework
  ● Skeleton   one command builds, tests and lints · CI on Linux/macOS/Windows
  ● Slice 1/9  import with validation · micro-design → tests → gates green → commit
  ● Review     independent reviewer: 2 major, 5 minor → added to the plan
  ...
  Readiness 64% (14/22) · about 3–5 h left · 5h limit: 41%
```

<p align="center"><img src="remote/docs/screenshots/phone-demo.gif" alt="데모 실행 중인 autopilot 휴대폰 앱: 준비도가 30%에서 100%로 오르고 현재 단계와 마지막으로 끝낸 항목이 바뀐다" width="300"></p>
<p align="center"><sub>휴대폰에서 실행을 따라가세요. <a href="remote/README.md">휴대폰 앱</a>으로 지시를 보내거나 실행을 멈출 수도 있습니다(데모 프로젝트).</sub></p>

## 하는 일

- **멈추라고 할 때까지 일합니다.** Stop hook이 Claude를 다시 작업으로 돌려보냅니다. 실행은 당신의 한마디, 마감 시각, 사용량 한도, 또는 독립 리뷰 두 번이 연속으로 사소한 지적만 찾아냈을 때 끝납니다. 세션이 죽으면(충돌, 재시작) 상태 표시줄이 그 사실과 재개 방법을 알려 줍니다.
- **만들기 전에 계획합니다.** 먼저 아키텍처와 확인 가능한 기준을 적은 Bar를 만든 다음, 검증된 수직 슬라이스로 진행합니다.
- **작업을 증명합니다.** 변경마다 품질 게이트를 실행하고, 독립 리뷰어가 검토하며, 실제로 무엇을 실행했는지 영수증을 남깁니다.
- **코드를 안전하게 지킵니다.** 롤백 태그가 달린 전용 브랜치를 쓰고, 커밋은 로컬에만 하며, push는 절대 하지 않습니다. 단, `deliver=pr`을 켜면 그 브랜치만 푸시하고 검토용 초안 pull request를 엽니다. 암호나 터치를 요구하는 서명 키 때문에 멈추지 않습니다. `sign=auto`(기본값)에서는 실행의 커밋을 서명 없이 만들고 git 설정은 건드리지 않으며, 병합할 때 서명하는 방법을 알려 줍니다. 시작할 때마다 먼저 안전 가드가 작동하는지 확인합니다.
- **한도를 지킵니다.** 직접 설정한 5시간 및 주간 임계값(기본 70%; 주간 임계값은 기본적으로 일요일과 주간 초기화 전 24시간에는 적용되지 않음)에서, 또는 한 번의 실행에 대해 지정한 수치에서 멈춥니다. 또한 창이 초기화되기 한참 전에 소진되지 않도록 사용량을 배분합니다("use it all"이라고 보내면 현재 창에서는 이를 해제합니다).

## 설치

Claude Code에서:

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot@vobank
```

그런 다음 Claude Code를 다시 시작하고 `/autopilot:try`를 실행하세요. 모든 것이 작동하는지 확인하는 2분짜리 점검입니다. 안내형 설치 프로그램도
있습니다([install.sh / install.ps1](https://github.com/Vobank/claude-code-autopilot/releases/latest), [자세히](install/README.md)).

처음 `enable autopilot`을 실행한 뒤 `/autopilot:doctor`를 실행하세요. 사용량 한도 데이터와 Stop 훅이 설정되었는지 확인하고 문제마다 해결 방법을 알려 줍니다. 상태 표시줄이 한 번 실행되기 전까지는 한도 데이터가 아직 없다는 경고가 나와도 정상입니다.

**요구 사항:** 플러그인을 지원하는 Claude Code, bash(Windows에서는 [Git for Windows](https://git-scm.com/download/win)),
롤백 지점을 위한 git, Python 3(시작할 때 한도를 기록하는 상태 표시줄을 등록하고 차단 상한을 설정하는 데 사용하며, 없으면 한도가 적용되지 않습니다), 한도 규칙을 위한 claude.ai Pro 또는 Max 로그인. Windows, Linux, macOS에서 동작합니다. 메인 세션은 Opus에서 실행합니다(Sonnet과 Haiku도 되지만 덜 좋습니다). Fable이나 Mythos에서는 시작하지 않으니 `/model opus`로 바꾸세요.

**2.2.x에서 업그레이드:** 이전에 실행한 적 있는 프로젝트에서의 첫 시작은 한 번 거부됩니다. Autopilot은 이전 상태를
따로 치워 두고, 그것을 되돌리는 명령 하나를 출력합니다.

## 사용법

| 이렇게 말하세요 | 일어나는 일 |
|---|---|
| `enable autopilot` | 시작하거나, 로그에서 이어서 진행합니다 |
| `enable autopilot for 3 hours` | 마감 시간을 정해 시작합니다 |
| `enable autopilot until 14% of the weekly limit` | 주간 한도가 14%에 도달하면 멈춥니다 |
| Esc를 누른 다음 `how much is left?` | 준비도, 남은 시간, 당신을 기다리는 일 |
| `turn off autopilot` · `/autopilot:stop` | 커밋하고 보고서와 요약을 작성합니다. `stop`만 말하면 일시 정지만 합니다 |
| `/autopilot:task <goal>` | 격리된 병렬 세계에서 한 가지 작업을 한 뒤 보고서를 냅니다([태스크 모드](docs/task-mode.md)) |
| `/autopilot:doctor` | 설치를 점검하고 문제마다 해결 방법을 알려 줍니다 |

[휴대폰 앱](remote/README.md)으로 휴대폰에서, 또는 [패널](panel/README.md)로 채팅 옆에서 실행을 따라가 보세요.

일상적인 명령을 허용하거나 권한 모드를 전환하세요(Shift+Tab). 그렇지 않으면 autopilot이 승인을 기다립니다. 긴 실행은 토큰을 많이 사용하므로 한도 규칙이 있습니다. 제거 방법: [Uninstall](docs/guide.md#uninstall).

## FAQ

**테스트가 계속 실패하면 어떻게 하나요?**
다른 접근을 시도하고 도움이 되지 않은 변경은 되돌립니다. 3번 실패하면 해당 항목을 이유와 함께 "Stuck"에 기록하고 다른 작업으로 넘어갑니다. 통과시키려고 테스트나 품질 게이트를 약화하거나 삭제하지 않습니다. 막힌 항목은 로그와 최종 보고서에 나타납니다. 진전 없이 여러 번 연속 중지되면(`idle_limit`, 기본값 3) Stop 훅이 오토파일럿을 끕니다.

## 문서

- [가이드](docs/guide.md)(영어): 설정, 한도, 교훈, 안전, 문제 해결, 제거, 개발
- [작동 방식](docs/how-it-works.md) · [아키텍처](docs/architecture.md) · [태스크 모드](docs/task-mode.md)
- [보안](SECURITY.md) · [변경 기록](CHANGELOG.md) · [기여하기](CONTRIBUTING.md)

## 라이선스

[MIT](LICENSE)
