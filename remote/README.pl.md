# Autopilot Remote — aplikacja autopilot na telefon

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [**Polski**](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

Obserwuj, co robi [autopilot](../README.md), i steruj nim z telefonu: bieżący krok, gotowość, termin, limity subskrypcji, co czeka na ciebie, pełny dziennik, a do tego **wyślij Claude instrukcję** lub **zatrzymaj przebieg**.

## Szybki start

1. Zainstaluj w Claude Code:

   ```text
   /plugin marketplace add Vobank/claude-code-autopilot
   /plugin install autopilot-remote@vobank
   ```

2. W projekcie, w którym działa autopilot, powiedz **„uruchom aplikację mobilną autopilota”** (albo wykonaj `/autopilot-remote:start`).
3. Na komputerze otworzy się strona parowania. Zeskanuj jej kod QR aparatem telefonu.

Telefon musi być w tej samej sieci Wi-Fi co komputer albo oba urządzenia w [Tailscale](https://tailscale.com), gdy jesteś poza domem.
Użyj aplikacji na Androida (APK w [Releases](https://github.com/Vobank/claude-code-autopilot/releases)) albo dowolnej przeglądarki w telefonie.

## Co możesz zrobić

- **Podglądać** bieżący krok, postęp, termin, limity, to, co czeka na ciebie, dziennik i sesję na żywo (`/api/session`).
- **Sterować:** wysłać Claude polecenie, wstrzymać, wznowić lub zatrzymać uruchomienie.
- **Decydować:** zatwierdzać, wetować lub dopytywać o wybory, które autopilot podjął samodzielnie.
- **Obudzić komputer**, gdy jest wyłączony, za pomocą opcjonalnego [vobank-wake](https://github.com/Vobank/vobank-wake).
- Interfejs w **13 językach**, jasny i ciemny motyw. Bez chmury i konta: mały serwer na twoim komputerze.

## Bezpieczeństwo

Serwer używa zwykłego HTTP (bez TLS) i domyślnie nasłuchuje na wszystkich interfejsach sieciowych (`0.0.0.0`), więc każdy w tej samej sieci może się z nim połączyć. Każde żądanie jest podpisane tokenem, który jest pokazywany tylko na Twoim komputerze (kod QR) i nigdy nie jest wysyłany przez sieć, dlatego osoba w sieci nie może wysyłać poleceń ani powtarzać lub zmieniać żądań. Ale **nic nie jest szyfrowane**: status, tekst logu, sesję na żywo i Twoje instrukcje może odczytać każdy, kto podsłuchuje sieć, a w przeglądarce telefonu (nie w aplikacji na Androida) sam kod strony nie jest uwierzytelniony, więc atakujący pośrodku mógłby go podmienić i ukraść token. Bezpieczne konfiguracje: zaufana sieć domowa albo `--local` (tylko 127.0.0.1) za [Tailscale](https://tailscale.com) (`tailscale serve`) lub innym tunelem/VPN. Nigdy nie wystawiaj serwera do internetu. Szczegóły: [docs/security.md](docs/security.md).

## Dokumentacja

- [Przewodnik](docs/guide.md) (po angielsku): parowanie, wszystkie funkcje, poza domem, opcje serwera, budowanie aplikacji na Androida, testy
- [Bezpieczeństwo](docs/security.md) (po angielsku): model zagrożeń, przepływ danych, wszystkie reguły

Pełna dokumentacja: [README.md (angielski)](README.md)
