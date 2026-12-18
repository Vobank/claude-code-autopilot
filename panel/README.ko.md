# Autopilot Panel

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [**한국어**](README.ko.md)

[autopilot](../README.md) 플러그인을 위한 실시간 패널로, Claude Code가 채팅 옆에 그려 줍니다. 터미널, 데스크톱 앱, VS Code, Claude 모바일 앱(Remote Control 경유)에서 볼 수 있습니다.

표시 내용:

- 이 프로젝트에서 autopilot이 켜져 있는지, 어느 세션이 실행을 소유하는지, 마감까지 남은 시간.
- 목표, 실행이 지금 하고 있는 작업, 마지막으로 끝낸 단계, 진행률. `.autopilot/log.md`(이전 버전 플러그인으로 시작한 실행은 `.claude/autopilot/log.md`)에서 읽습니다.
- 5시간 한도와 주간 한도를 막대로 표시하며, autopilot이 멈추는 임계값과 초기화까지 남은 시간도 보여 줍니다.
- 임계값(`five_hour_limit`, `weekly_limit`, `idle_limit`)을 바꾸는 버튼. `~/.claude/autopilot.conf`에 바로 저장됩니다(주석과 다른 줄은 유지됩니다).
- **Stop autopilot** 버튼(실행을 소유한 세션에서만). 별도 파일 `.claude/autopilot/stop`(`stop=1`)을 기록합니다. 세션이 다음에 멈출 때 Stop 훅이 실행을 끄고, 현재 단계를 마친 뒤 커밋하고 요약합니다. 편집 도중에 끊기는 일은 없습니다.
- 실행이 스스로 멈추거나 "Waiting for you"에 항목이 추가될 때의 알림(Remote Control이 연결되어 있으면 휴대폰으로 전달됩니다).

autopilot이 켜진 프로젝트에서 세션이 시작되면 패널이 자동으로 열립니다. 언제든 `/autopilot-panel`로 열 수 있습니다. 레이블은 `autopilot.conf`의 `lang=`(`en`, `ru`, `zh-CN`, `es`, `pt-BR`, `de`, `fr`, `it`, `ja`, `ko`, `tr`, `pl`, `uk`; 별칭 `zh`, `pt`; 그 외 값은 `en`)를 따릅니다.

## 설치

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot-panel@vobank
```

function hook 플러그인을 지원하는 Claude Code 버전(2.1.330 이상)이 필요하며, `autopilot` 플러그인 또는 독립 실행형 autopilot 설치와 함께 동작합니다. 프로젝트의 `.claude/autopilot/` 및 `.autopilot/` 파일을 읽기만 하고, 쓰는 것은 정확히 세 가지입니다. 임계값 버튼을 누를 때의 `autopilot.conf`, Stop을 누를 때의 `.claude/autopilot/stop`, 그리고 매 턴 뒤에 Claude Code가 이 세션에 대해 보고하는 한도 수치로 기록하는 `~/.claude/autopilot-usage`입니다. 덕분에 터미널 상태 표시줄이 없는 환경(데스크톱 앱, VS Code, 모바일)에서도 훅의 한도 데이터가 최신 상태로 유지됩니다. 네트워크 호출은 하지 않습니다.

## 개발

```
claude plugin validate panel
claude plugin test panel
```

전체 문서: [README.md(영어)](README.md).
