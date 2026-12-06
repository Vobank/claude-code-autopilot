# Autopilot Remote — autopilot 폰 앱

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [**한국어**](README.ko.md)

[autopilot](../README.md)이 무엇을 하고 있는지 폰에서 보고 조종하세요. 현재 단계, 준비 상태, 마감 시간, 구독 한도, 사용자를 기다리는 항목, 전체 로그를 볼 수 있고, **Claude에게 지시를 보내거나** **실행을 중지**할 수도 있습니다.

- **Android 앱**(APK는 [GitHub Releases](https://github.com/Vobank/claude-code-autopilot/releases)) 또는 **아무 폰 브라우저**(홈 화면에 추가할 수 있으며, iPhone에서는 홈 화면 아이콘이 별도의 저장소를 가지므로 페어링 링크를 한 번 거기에 붙여 넣으세요).
- **클라우드도 계정도 없음:** 컴퓨터에서 도는 작은 서버(Python 3.9+, 표준 라이브러리만)가 앱을 제공하며 페어링된 폰에만 응답합니다.
- **오프라인 대응:** 컴퓨터에 연결할 수 없으면 앱이 마지막 데이터를 유지하고 마지막 갱신 시각을 보여 주며, 간격을 늘려 가며 다시 시도합니다(다시 시도 버튼은 즉시). 보낸 메시지는 Claude가 받을 때까지 '대기 중', 받은 뒤에는 '전달됨'으로 표시됩니다.
- 컴퓨터의 모든 응답에도 서명이 붙으며, 검증에 실패한 응답은 표시되지 않습니다('응답이 진짜가 아님').
- **13개 언어** 인터페이스, 라이트/다크 테마.

## 설치

```text
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot-remote@vobank
```

그런 다음 autopilot이 실행 중인 프로젝트에서 Claude에게 **“start the autopilot phone app”**이라고 요청하세요(또는 `/autopilot-remote:start` 실행). Claude가 서버를 백그라운드에서 시작합니다.

Claude Code 플러그인 없이: `python3 remote/server/autopilot_remote.py --project /path/to/project`(Windows: `py remote\server\autopilot_remote.py --project C:\path\to\project`).

## 폰 페어링

1. 서버가 컴퓨터의 브라우저에서 **페어링 페이지**를 자동으로 엽니다. 이것은 웹 주소가 아니라 비공개 로컬 파일 `<config>/autopilot-remote/pair.html`이며, 서버에는 페어링 URL이 없습니다. 열지 않으려면 `--no-browser`를 쓰세요. `--local`만 쓰고 `--host`가 없으면 QR 코드가 127.0.0.1을 가리키므로, 폰이 스캔하게 하려면 `--host`를 설정하세요.
2. 폰 카메라로 첫 번째 **브라우저**용 QR 코드를 스캔하고 링크를 브라우저에서 여세요(검색하지 마세요). *홈 화면에 추가*로 아이콘을 만들 수 있습니다. **Android 앱**용 코드는 “Android 앱을 설치했습니다” 아래에 접혀 있습니다. 먼저 APK를 설치하세요(Releases 페이지 → `autopilot-remote-<version>.apk`). 없으면 웹 검색이 열립니다.
3. 폰과 컴퓨터는 같은 네트워크에 있어야 합니다. Windows에서는 요청이 뜨면 Python을 **개인 네트워크**에서 방화벽 허용하세요.

모든 폰의 페어링을 해제하려면 서버를 멈추고 `--new-token`으로 다시 시작하세요.

## 할 수 있는 일

| 폰에서 | 컴퓨터에서 일어나는 일 |
|---|---|
| 상태 보기 | `.claude/autopilot/on`과 `log.md`를 읽습니다. 한도는 `~/.claude/autopilot-usage`에서 가져와 `autopilot.conf`의 `five_hour_limit` / `weekly_limit`과 비교해 표시합니다 |
| 지시 보내기 | 파일 하나를 씁니다: `<config>/autopilot-remote/inbox/<owner session id>/<time>-<rand>.msg`(프로젝트 밖, 원자적으로 기록, 미전달 최대 20개, 각 2000자). 소유 세션이 다음에 멈출 때 그 Stop hook이 모두를 순서대로, 통째로, 사용자의 메시지로 Claude에게 전달하고 `.sent`로 이름을 바꾸고, 그것이 시작한 턴의 다음 중지 때 삭제합니다(그 이유가 유실되었다면 전달 후 하루 안에 새 턴이 “다시 보냄” 표시와 함께 다시 받습니다). |
| 중지 | `.claude/autopilot/stop`을 씁니다(autopilot 패널의 Stop과 같은 파일). Claude는 현재 단계를 마치고 커밋한 뒤 요약합니다. |
| 일시 정지 / 재개 | `.claude/autopilot/paused-user`를 만들거나 지웁니다. Claude는 현재 단계를 마치고 기다리며, 재개하면 파일이 지워집니다. Claude가 이미 멈춰 있다면 컴퓨터에서 아무 메시지나 입력하세요. |
| 로그 열기 | `log.md`를 보여 줍니다(마지막 64 KB까지) |

autopilot 중이 **아닌** 세션과 대화하려면 공식 Claude 앱의 Remote Control을 쓰세요. Autopilot Remote는 한눈에 보는 대시보드로 이를 보완하며, 폰에 Claude 계정이 없어도 동작합니다.

## 외출 중에

서버는 로컬 네트워크에서 평문 HTTP로 통신합니다. 어디서든 접속하려면 두 기기를 모두 [Tailscale](https://tailscale.com)에 넣으세요(개인 사용 무료, 종단 간 암호화):

```bash
tailscale serve --bg 8787                                          # HTTPS at https://<pc>.<tailnet>.ts.net
python3 remote/server/autopilot_remote.py --project . --local --host https://<pc>.<tailnet>.ts.net
```

`--local`은 이 컴퓨터에서만 수신합니다(Tailscale serve가 여기로 전달). `--host`는 기억되며 그 주소를 페어링 QR 코드에 넣습니다. 포트 포워딩으로 서버를 공용 인터넷에 **노출하지 마세요**. 터널(예: Cloudflare Tunnel)을 쓴다면 터널의 접근 제어로도 보호하세요.

## 꺼진 PC 켜기(선택, vobank-wake)

꺼진 컴퓨터는 휴대폰에 응답할 수 없습니다. [vobank-wake](https://github.com/Vobank/vobank-wake)(`/plugin install wake@vobank`)는 별도의 프로그램으로, 집에서 항상 켜져 있는 작은 도우미(Raspberry Pi, 오래된 Android 휴대폰, NAS)가 Wake-on-LAN 패킷을 보냅니다. 그 페어링 링크(`vobank-wake://pair?...`, QR 코드가 출력됩니다)를 Android 앱에서 열면 “컴퓨터에 연결할 수 없습니다” 화면에 **PC 켜기** 버튼이 생기고, 서명된 요청을 보내는 릴레이 자체 페이지가 열립니다. **웨이크 릴레이 삭제** 로 다시 지울 수 있습니다. PWA는 안내만 하며(PWA는 PC가 제공하기 때문), 사용하지 않으면 아무것도 바뀌지 않습니다. 릴레이가 저장되어 있으면 컴퓨터가 응답하지 않을 때 메인 페이지에 나오는 배너에도 **컴퓨터가 꺼져 있나요? 켜기** 가 표시되며, 그 화면을 엽니다. 집에 항상 켜진 기기가 없나요? vobank-wake의 체크인 모드(PC가 종료 대신 절전)는 기기가 필요 없으며, 휴대폰용 버튼은 `checkin enable` 이 만들어 줍니다.

## 서버 옵션

| 옵션 | 의미 |
|---|---|
| `--project DIR` | 감시할 프로젝트. 여러 번 지정 가능. `~/.claude/autopilot-remote.json`에 기억된 목록을 **대체**합니다. 기본값: 기억된 목록, 없으면 현재 폴더 |
| `--add-project DIR` | 기억된 목록에 프로젝트를 추가하고 나머지는 유지(start 스킬이 사용) |
| `--port N` | 포트(기본 8787, 기억됨) |
| `--local` | 127.0.0.1에서만 수신(Tailscale serve 또는 터널 뒤, 기억됨). `--host`가 없으면 QR 코드가 127.0.0.1을 가리킴 |
| `--lan` | 로컬 네트워크에서 다시 수신(기억된 `--local`을 취소) |
| `--stop` | 이 컴퓨터에서 실행 중인 서버를 중지. 프로젝트를 추가하려면 다시 시작 |
| `--host NAME` | 페어링 링크 주소: 이름/IP 또는 `https://pc.tailnet.ts.net` 같은 전체 오리진(기억됨) |
| `--new-token` | 새 토큰 발급. 페어링된 모든 폰이 다시 페어링해야 함 |
| `--no-browser` | 페어링 페이지를 자동으로 열지 않음(파일은 계속 기록됨) |
| `--autostart on\|off\|status` | 로그인할 때 서버를 시작해 PC가 켜져 있으면 휴대폰 페이지가 항상 동작하게 합니다(`on`, 관리자 권한 불필요). `off`로 해제, `status`로 확인. 프로젝트에서 한 번 시작해 두어야 합니다(`/autopilot-remote:start`) |

## 보안

- **토큰은 네트워크로 전송되지 않습니다.** 무작위 256비트 토큰(`~/.claude/autopilot-remote.json`, 모드 600)은 페어링 QR 코드로 한 번만 공유됩니다(URL 프래그먼트 안에 있으며 브라우저는 이를 전송하거나 기록하지 않습니다). 이후 모든 API 호출은 서명됩니다. 헤더 `X-AR-Time`, `X-AR-Nonce`, `X-AR-Sig`(HMAC-SHA256)를 사용합니다. 요청은 서명 후 120초 동안 유효하고 각 nonce는 한 번만 허용되므로, Wi-Fi를 엿듣는 사람은 토큰이 아닌 서명만 보게 되며 요청을 재전송하거나 변조할 수 없습니다.
- **암호화되지 않습니다. 유의하세요.** 상태, 로그 텍스트, 사용자의 지시는 LAN에서 평문 HTTP로 오가며 Wi-Fi를 스니핑하는 사람이 읽을 수 있습니다. 신뢰할 수 없는 네트워크에서는 Tailscale(암호화)을 쓰세요.
- **통제할 수 없는 네트워크에서는 브라우저 대신 Android 앱을 쓰세요.** Android 앱은 웹 앱의 자체 사본을 가지고 토큰을 비공개 저장소에 보관합니다. 브라우저/홈 화면 버전은 컴퓨터 주소에서 코드를 불러오고 그 주소의 브라우저 저장소에 토큰을 보관합니다. 그래서 폰이 나중에 다른 네트워크(호텔 Wi-Fi 등)에 접속해 같은 주소에서 다른 머신이 응답하거나, 같은 Wi-Fi의 누군가가 컴퓨터를 사칭하면 그 머신이 자기 페이지를 제공해 토큰을 읽을 수 있습니다. 외출 중 브라우저 버전은 `tailscale serve`를 통한 HTTPS를 쓰고, 신뢰할 수 없는 네트워크에서는 의심되면 `--new-token`으로 폐기하세요.
- **페어링 엔드포인트 없음.** 서버는 `<config>/autopilot-remote/pair.html`을 비공개 로컬 파일로 기록하고 엽니다. `/pair`와 `/pair/info`는 존재하지 않으므로 리버스 프록시나 터널이 토큰을 유출할 수 없습니다.
- **스로틀링:** 실패한 서명만 집계합니다(주소당 10분에 20회). 유효한 서명은 절대 차단되지 않습니다. 연결은 최대 32개(주소당 8개), 요청 본문은 최대 16 KB.
- **지시는 프로젝트 밖에 저장됩니다:** `<config>/autopilot-remote/inbox/<session id>/*.msg`, 메시지당 파일 하나, 원자적으로 기록, 미전달 최대 20개, 각 2000자. 프로젝트 안의 어떤 것도 폰 메시지로 취급되지 않으므로 클론한 저장소가 메시지를 심을 수 없습니다.
- **쓰기 범위가 좁습니다:** 서버는 이 메시지 파일들과 `stop`, `paused-user`만 씁니다(나열한 프로젝트에서, autopilot이 실행 중일 때만). 명령을 실행하지 않으며 다른 파일도 읽지 않습니다.
- **지시는 설계상 신뢰되는 입력입니다:** 토큰을 가진 사람은 채팅에 입력하는 것과 똑같이 Claude에게 무엇을 할지 말할 수 있습니다. 페어링 페이지와 `~/.claude/autopilot-remote.json`을 비밀번호처럼 다루세요. `--new-token`은 모든 폰을 폐기합니다.

전체 문서: [README.md(영어)](README.md)

**세션 보기**: 각 프로젝트 카드의 읽기 전용 «세션 (실시간)» 영역(`GET /api/session`, 열려 있는 동안 3초마다 갱신)은 터미널에서 Claude가 하는 일(내 입력, Claude의 답변, 도구 호출당 한 줄: 이름과 설명)을 보여 줍니다. 비밀이 들어 있기 쉬운 명령 출력, 파일 내용, 도구 입력은 의도적으로 표시하지 않으며, 명백한 키는 가려집니다. 최선의 노력일 뿐이며, Claude 자신의 답변이 파일 내용을 인용할 수 있습니다. 밀린 항목이 많으면(새 항목 400개 초과) 서버는 추가 페이지 없이 최신 400개만 반환하고, 화면에 “(이전 항목 건너뜀)” 줄이 표시됩니다.
