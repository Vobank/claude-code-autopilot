# Autopilot Remote — autopilot 폰 앱

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [**한국어**](README.ko.md)

[autopilot](../README.md)이 무엇을 하고 있는지 폰에서 보고 조종하세요. 현재 단계, 준비 상태, 마감 시간, 구독 한도, 사용자를 기다리는 항목, 전체 로그를 볼 수 있고, **Claude에게 지시를 보내거나** **실행을 중지**할 수도 있습니다.

## 빠른 시작

1. Claude Code에서 설치합니다:

   ```text
   /plugin marketplace add Vobank/claude-code-autopilot
   /plugin install autopilot-remote@vobank
   ```

2. autopilot이 실행 중인 프로젝트에서 **“autopilot 휴대폰 앱 시작해 줘”**라고 말하세요(또는 `/autopilot-remote:start` 실행).
3. 컴퓨터에 페어링 페이지가 열립니다. 그 QR 코드를 휴대폰 카메라로 스캔하세요.

휴대폰은 컴퓨터와 같은 Wi-Fi에 있어야 하며, 외출 중에는 둘 다 [Tailscale](https://tailscale.com)에 연결해야 합니다.
Android 앱([Releases](https://github.com/Vobank/claude-code-autopilot/releases)의 APK) 또는 아무 휴대폰 브라우저를 사용하세요.

## 할 수 있는 일

- 현재 단계, 진행률, 마감, 한도, 내 확인을 기다리는 항목, 로그, 실시간 세션(`/api/session`)을 **확인**합니다.
- **조종:** Claude에게 지시를 보내고, 실행을 일시 중지·재개·중지합니다.
- **결정:** autopilot이 스스로 내린 선택을 승인하거나 거부하거나 질문합니다.
- 선택 사항인 [vobank-wake](https://github.com/Vobank/vobank-wake)로 꺼진 **PC를 깨웁니다**.
- **13개 언어** 인터페이스, 밝은/어두운 테마. 클라우드도 계정도 없이, 내 컴퓨터의 작은 서버만 사용합니다.

## 보안

서버는 일반 HTTP(TLS 없음)로 동작하며 기본적으로 모든 네트워크 인터페이스(`0.0.0.0`)에서 수신하므로 같은 네트워크의 누구나 접속할 수 있습니다. 모든 요청은 컴퓨터 화면(QR 코드)에만 표시되고 네트워크로는 절대 전송되지 않는 토큰으로 서명되므로, 네트워크에 있는 사람은 명령을 보내거나 요청을 재전송·변조할 수 없습니다. 하지만 **아무것도 암호화되지 않습니다**. 상태, 로그 텍스트, 실시간 세션, 사용자의 지시는 네트워크를 도청하는 사람이 읽을 수 있으며, 휴대폰 브라우저(Android 앱 제외)에서는 페이지 코드 자체가 인증되지 않아 중간자가 이를 바꿔치기해 토큰을 훔칠 수 있습니다. 안전한 구성: 신뢰할 수 있는 가정 네트워크, 또는 [Tailscale](https://tailscale.com)(`tailscale serve`) 같은 터널/VPN 뒤에서 `--local`(127.0.0.1만 수신) 사용. 서버를 인터넷에 노출하지 마세요. 자세한 내용: [docs/security.md](docs/security.md).

## 문서

- [가이드](docs/guide.md) (영어): 페어링, 모든 기능, 외출 중 사용, 서버 옵션, Android 앱 빌드, 테스트
- [보안](docs/security.md) (영어): 위협 모델, 데이터 흐름, 모든 규칙

전체 문서: [README.md(영어)](README.md)
