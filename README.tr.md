# Autopilot for Claude Code

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [**Türkçe**](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

**Web sitesi:** [vobank.github.io/vobank-site](https://vobank.github.io/vobank-site/tr/index.html) — Claude Code için tüm Vobank eklentileri tek yerde

**Claude Code'un, siz kapatana kadar projeniz üzerinde çalışmaya devam etmesini sağlayın.**
Autopilot kod yazmadan önce mimariyi planlar, doğrulanmış dikey dilimler hâlinde inşa eder,
her değişiklikte kalite kapılarınızı çalıştırır, işi didik didik eden bağımsız bir gözden geçirici çağırır
ve yirmi dakika sonra "Bitti!" demeden saatlerce çalışmaya devam eder.

[Nasıl yapıldı](docs/how-it-was-built.md) (İngilizce): kim neyi yaptı, ne ters gitti.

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

<p align="center"><img src="remote/docs/screenshots/phone-demo.gif" alt="Bir demo çalıştırması sırasında autopilot telefon uygulaması: hazır olma oranı %30'dan %100'e çıkarken geçerli adım ve son biten madde değişiyor" width="300"></p>
<p align="center"><sub>Çalıştırmayı telefonunuzdan izleyin; <a href="remote/README.md">telefon uygulaması</a> talimat da gönderir ve çalıştırmayı durdurabilir (demo proje).</sub></p>

## Ne yapar

- **Siz durdurana kadar çalışır.** Bir Stop hook'u Claude'u işe geri gönderir. Çalışma sizin sözünüzle, bir son tarihte, bir kullanım sınırında ya da art arda iki bağımsız inceleme yalnızca ufak şeyler bulduğunda sona erer. Oturumu ölürse (çökme, yeniden başlatma), durum satırı bunu ve nasıl devam edileceğini söyler.
- **İnşa etmeden önce planlar.** Önce mimari ve kontrol edilebilir ölçütlerden oluşan yazılı bir çıta, ardından doğrulanmış dikey dilimler.
- **İşini kanıtlar.** Her değişiklikte kalite kapılarınız, bağımsız bir gözden geçirici ve gerçekte nelerin çalıştırıldığını gösteren bir makbuz.
- **Kodunuzu güvende tutar.** Geri alma etiketli kendi dalı, yalnızca yerel commit'ler, asla push yok; `deliver=pr` açarsanız yalnızca o dalı gönderir ve incelemeniz için taslak bir pull request açar. Parola ya da dokunuş isteyen bir imza anahtarı onu durdurmaz: `sign=auto` (varsayılan) ile çalıştırmanın commit'leri imzasız yapılır, git yapılandırmanız değişmez ve birleştirirken nasıl imzalayacağınızı söyler. Her başlangıç önce güvenlik korumalarının çalıştığını denetler.
- **Sınırlarınıza saygı gösterir.** Belirlediğiniz 5 saatlik ve haftalık eşiklerde (varsayılan %70; haftalık eşik varsayılan olarak pazar günleri ve haftalık sıfırlamadan önceki son 24 saatte uygulanmaz) ya da bir çalıştırma için verdiğiniz değerde durur; ayrıca bir pencere sıfırlanmasından çok önce tükenmesin diye kullanımı yayar ("use it all" mesajı bunu geçerli pencere için kaldırır).

## Kurulum

Claude Code içinde:

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot@vobank
```

Ardından Claude Code'u yeniden başlatın ve `/autopilot:try` komutunu çalıştırın: her şeyin çalıştığını doğrulayan iki dakikalık bir kontrol. Rehberli bir kurulum programı da
mevcut ([install.sh / install.ps1](https://github.com/Vobank/claude-code-autopilot/releases/latest), [ayrıntılar](install/README.md)).

İlk `enable autopilot` komutundan sonra `/autopilot:doctor` komutunu çalıştırın: limit verilerinin ve Stop hook'unun kurulu olduğunu kontrol eder ve her sorun için bir çözüm söyler. Durum satırı bir kez çalışana kadar henüz limit verisi olmadığına dair bir uyarı normaldir.

**Gereksinimler:** Eklenti desteği olan Claude Code, bash (Windows'ta: [Git for Windows](https://git-scm.com/download/win)),
geri alma noktası için git, Python 3 (başlatma, sınırlarınızı kaydeden durum satırını kaydetmek ve engelleme üst sınırını ayarlamak için onu kullanır; o olmadan sınırlar uygulanmaz) ve sınır kuralları için claude.ai Pro veya Max girişi. Windows, Linux ve macOS. Ana oturum Opus üzerinde çalışır (Sonnet ve Haiku da çalışır, daha zayıf); Fable veya Mythos üzerinde başlamaz — `/model opus` ile geçin.

**2.2.x'ten yükseltme:** Daha önce çalıştırdığınız bir projedeki ilk başlatma bir kez reddedilir. Autopilot eski durumu kenara
alır ve onu geri koyan tek bir komut yazdırır.

## Kullanım

| Şunu söyleyin | Ne olur |
|---|---|
| `enable autopilot` | Başlar veya günlüğünden devam eder |
| `enable autopilot for 3 hours` | Bir son tarihle başlar |
| `enable autopilot until 14% of the weekly limit` | Haftalık sınır %14'e ulaşınca durur |
| Esc, ardından `how much is left?` | Hazır olma oranı, kalan süre, sizi bekleyenler |
| `turn off autopilot` · `/autopilot:stop` | Commit eder, bir rapor ve özet yazar. Tek başına `stop` yalnızca duraklatır |
| `/autopilot:task <goal>` | Yalıtılmış paralel bir dünyada tek bir iş, ardından rapor ([görev modu](docs/task-mode.md)) |
| `/autopilot:doctor` | Kurulumu denetler ve her sorun için bir çözüm önerir |

Bir çalıştırmayı [telefon uygulaması](remote/README.md) ile telefonunuzdan ya da [panel](panel/README.md) ile sohbetin yanından izleyin.

Rutin komutlara izin verin veya izin modunu değiştirin (Shift+Tab); aksi halde autopilot onaylarınızı bekler. Uzun çalışmalar çok token harcar: limit kuralları bunun için var. Kaldırmak için: [Uninstall](docs/guide.md#uninstall).

## SSS

**Bir test sürekli başarısız olursa ne yapar?**
Farklı bir yaklaşım dener ve işe yaramayanı geri alır. 3 başarısız denemeden sonra maddeyi nedeniyle birlikte "Stuck" altına kaydeder ve başka işe geçer. Yeşil almak için hiçbir testi ya da kalite kapısını zayıflatmaz veya silmez. Takılan maddeler günlükte ve son raporda görünür. Art arda birkaç durmada ilerleme olmazsa (`idle_limit`, varsayılan 3), Stop kancası otomatik pilotu kapatır.

## Belgeler

- [Kılavuz](docs/guide.md) (İngilizce): yapılandırma, sınırlar, dersler, güvenlik, sorun giderme, kaldırma, geliştirme
- [Nasıl çalışır](docs/how-it-works.md) · [Mimari](docs/architecture.md) · [Görev modu](docs/task-mode.md)
- [Güvenlik](SECURITY.md) · [Değişiklik günlüğü](CHANGELOG.md) · [Katkıda bulunma](CONTRIBUTING.md)

## Lisans

[MIT](LICENSE)
