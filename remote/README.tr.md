# Autopilot Remote — autopilot telefon uygulaması

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [**Türkçe**](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

[autopilot](../README.md)'ın ne yaptığını telefonunuzdan izleyin ve yönetin: geçerli adım, hazır olma durumu, son tarih, abonelik limitleri, sizi bekleyenler, tam günlük; ayrıca **Claude'a talimat gönderin** veya **çalışmayı durdurun**.

## Hızlı başlangıç

1. Claude Code içinde kurun:

   ```text
   /plugin marketplace add Vobank/claude-code-autopilot
   /plugin install autopilot-remote@vobank
   ```

2. autopilot’un çalıştığı projede **“autopilot telefon uygulamasını başlat”** deyin (veya `/autopilot-remote:start` çalıştırın).
3. Bilgisayarda bir eşleştirme sayfası açılır. QR kodunu telefonun kamerasıyla tarayın.

Telefon bilgisayarla aynı Wi-Fi ağında olmalı; evden uzaktayken ikisi de [Tailscale](https://tailscale.com) üzerinde olmalıdır.
Android uygulamasını ([Releases](https://github.com/Vobank/claude-code-autopilot/releases) sayfasındaki APK) veya herhangi bir telefon tarayıcısını kullanın.

## Neler yapabilirsiniz

- Geçerli adımı, ilerlemeyi, son tarihi, limitleri, sizi bekleyenleri, günlüğü ve canlı oturumu (`/api/session`) **izleyin**.
- **Yönlendirin:** Claude’a bir talimat gönderin, çalışmayı duraklatın, sürdürün veya durdurun.
- **Karar verin:** autopilot’un kendi başına yaptığı seçimleri onaylayın, veto edin veya sorun.
- İsteğe bağlı [vobank-wake](https://github.com/Vobank/vobank-wake) ile kapalı olan **bilgisayarı uyandırın**.
- **13 dilde** arayüz, açık ve koyu tema. Bulut yok, hesap yok: bilgisayarınızda çalışan küçük bir sunucu.

## Güvenlik

Her istek, ağ üzerinden hiç geçmeyen bir belirteçle imzalanır; bu yüzden tekrar oynatılamaz veya değiştirilemez. Yerel
ağda trafiğin kendisi şifrelenmez; evden uzaktayken Tailscale kullanın. Ayrıntılar: [docs/security.md](docs/security.md).

## Belgeler

- [Kılavuz](docs/guide.md) (İngilizce): eşleştirme, tüm özellikler, evden uzakta kullanım, sunucu seçenekleri, Android uygulamasını derleme, testler
- [Güvenlik](docs/security.md) (İngilizce): tehdit modeli, veri akışı, tüm kurallar

Tam belgeler: [README.md (İngilizce)](README.md)
