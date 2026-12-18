# Autopilot Panel

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [**Türkçe**](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

[autopilot](../README.md) eklentisi için, Claude Code'un sohbetin yanında çizdiği canlı bir panel: terminalde, masaüstü uygulamasında, VS Code'da ve Claude mobil uygulamasında (Remote Control üzerinden).

Şunları gösterir:

- autopilot'un bu projede açık olup olmadığını, çalışmanın hangi oturuma ait olduğunu ve bitiş zamanına kalan süreyi;
- hedefi, çalışmanın şu an üzerinde durduğu işi, son tamamlanan adımı ve hazırlık yüzdesini (`.autopilot/log.md`; eski bir eklenti sürümüyle başlatılan çalışmada `.claude/autopilot/log.md` dosyasından okunur);
- 5 saatlik ve haftalık abonelik limitlerini çubuklar olarak, autopilot'un durduğu eşikle ve sıfırlanmaya kalan süreyle;
- eşikleri (`five_hour_limit`, `weekly_limit`, `idle_limit`) değiştiren düğmeleri; doğrudan `~/.claude/autopilot.conf` dosyasına kaydedilir (yorumlar ve diğer satırlar korunur);
- bir **Stop autopilot** düğmesini (yalnızca çalışmanın sahibi oturumda): ayrı bir `.claude/autopilot/stop` dosyası yazar (`stop=1`). Oturumun bir sonraki durmasında Stop hook çalışmayı kapatır; çalışma mevcut adımı bitirir, commit atar ve özetler. Hiçbir şey düzenlemenin ortasında kesilmez;
- çalışma kendiliğinden durduğunda veya «Waiting for you» altına bir madde eklediğinde bir bildirimi (Remote Control bağlıyken telefonunuza ulaşır).

Panel, autopilot'un açık olduğu bir projede oturum başlayınca kendiliğinden açılır. İstediğiniz zaman `/autopilot-panel` ile açın. Etiketler `autopilot.conf` içindeki `lang=` değerini izler (`en`, `ru`, `zh-CN`, `es`, `pt-BR`, `de`, `fr`, `it`, `ja`, `ko`, `tr`, `pl`, `uk`; takma adlar `zh`, `pt`; başka her değer `en` olur).

## Kurulum

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot-panel@vobank
```

Function hook eklentilerini destekleyen bir Claude Code sürümü gerekir (2.1.330 veya üstü); `autopilot` eklentisiyle ya da bağımsız bir autopilot kurulumuyla birlikte çalışır. Yalnızca projenin `.claude/autopilot/` ve `.autopilot/` dosyalarını okur ve tam olarak üç şey yazar: bir eşik düğmesine bastığınızda `autopilot.conf`; Stop'a bastığınızda `.claude/autopilot/stop`; ve her turdan sonra, Claude Code'un bu oturum için bildirdiği limit değerlerinden `~/.claude/autopilot-usage`. Böylece terminal durum satırının olmadığı yerlerde (masaüstü uygulaması, VS Code, mobil) hook'un limit verisi güncel kalır. Ağ çağrısı yapmaz.

## Geliştirme

```
claude plugin validate panel
claude plugin test panel
```

Tam dokümantasyon: [README.md (İngilizce)](README.md).
