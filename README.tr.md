# Autopilot for Claude Code

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [**Türkçe**](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

**Web sitesi:** [vobank.github.io/vobank-site](https://vobank.github.io/vobank-site/tr/index.html) — Claude Code için tüm Vobank eklentileri tek yerde

**Claude Code'u, siz kapatana kadar çalışan kıdemli bir mühendislik ekibine dönüştürün.** Autopilot kod yazmadan önce mimariyi planlar, doğrulanmış dikey dilimler hâlinde geliştirir, her değişiklikte kalite kapılarınızı (quality gates) çalıştırır, işi didik didik eden bağımsız bir gözden geçirici çağırır ve yirmi dakika sonra «Bitti!» demek yerine saatlerce çalışmayı sürdürür.

> Aşağıda iki terim geçiyor. **Bar** = “bitti” tanımı: projeniz için yazılı, denetlenebilir ölçütler listesi. **Stop hook** = Claude turunu bitirmeye çalıştığında çalışan bir Claude Code hook'u; autopilot bunu Claude'u işe geri göndermek için kullanır.

## Çalıştırmadan önce

- **Git güvenliği.** Autopilot yeni bir `autopilot/YYYYMMDD-HHMM` dalı oluşturup oraya geçer, *izlenen* dosyalardaki commit edilmemiş değişikliklerinizi orada “State before autopilot” olarak commit eder ve başlangıcı `autopilot-start-YYYYMMDD-HHMM` etiketiyle işaretler; kendi dalınıza dokunulmaz. Bundan sonrası yalnızca yerel commit'lerdir, asla push etmez. Etikete dönmek için `roll everything back` deyin. Depo yoksa yerel olarak `git init` çalıştırır (asla ana dizinde veya dosya sisteminin kökünde değil), yoksa bir `.gitignore` oluşturur ve proje dosyalarını başlangıç noktası olarak commit eder (gizli bilgiler izlenmeden kalır); git yoksa geri dönüş noktası da yoktur. `.claude/autopilot/` (durumu) `.git/info/exclude` dosyasına eklenir.
- **Düzenlediği ayarlar.** `~/.claude/settings.json`: `statusLine` değerini ayarlar (mevcut olan saklanır ve görünmeye devam eder); durum satırı betiği `~/.claude/hooks/` içine kopyalanır. Projenin `.claude/settings.local.json` dosyası: `CLAUDE_CODE_STOP_HOOK_BLOCK_CAP` değerini `"1000"` yapar (yalnızca bu proje için) ve projenin paylaşılan ayarları kendi `statusLine` değerini tanımlıyorsa `statusLine` değerini de ayarlar. Claude Code izin isteyebilir. Projenin paylaşılan `.claude/settings.json` dosyası asla düzenlenmez. Tam liste ve kaldırma: [README.md](docs/guide.md#uninstall).
- **İlk çalıştırma.** Engelleme sınırı ayarı yalnızca yeni oturumlarda geçerli olur, bu yüzden ilk çalıştırma yaklaşık 8 turdan sonra durabilir: `claude --continue` yazın, kaldığı yerden devam eder.

## Kurulum

Claude Code içinde:

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot@vobank
```

Bir kabuktan: `claude plugin marketplace add Vobank/claude-code-autopilot && claude plugin install autopilot@vobank`.

**2.2.x veya daha eskisinden güncelleme:** Daha önce çalıştığınız bir projedeki ilk `enable autopilot` bir kez reddedilir: autopilot yalnızca bu bilgisayarda başlarken kendi kaydettiği durumu sürdürür. Eski `.claude/autopilot` dosyalarını okumadan `~/.claude/autopilot-untrusted/` klasörüne taşır ve onları geri koyan bir komut gösterir. Komutu çalıştırın (ya da sıfırdan başlamak için çalıştırmayın) ve yeniden `enable autopilot` deyin.

### Deneyin

Claude Code'da herhangi bir projeyi açın ve şunu yazın:

```
enable autopilot for 1 hour
```

Bir saat sonra kendiliğinden durur; daha erken bitirmek için `turn off autopilot` deyin (tek başına `stop` yalnızca duraklatır).

İsteğe bağlı: `/plugin install autopilot-panel@vobank` sohbetin yanına canlı bir panel ekler (bkz. [panel/README.md](panel/README.md)); `/plugin install autopilot-remote@vobank` çalışmayı telefondan izlemek ve yönetmek için küçük bir yerel sunucu ile uygulama ekler (bkz. [remote/README.md](remote/README.md)).

**Gereksinimler:** Claude Code; bash (macOS/Linux'ta yerleşik; Windows'ta [Git for Windows](https://git-scm.com/download/win)); git isteğe bağlıdır (geri dönüş noktası). Limit kuralları claude.ai Pro/Max girişi gerektirir; limit kullanımını Claude Code yalnızca o zaman bildirir. macOS: 2.2.0 sürümünden itibaren destekleniyor (/bin/bash 3.2 ile, [#2](https://github.com/Vobank/claude-code-autopilot/issues/2)).

## Kullanım

| Söyleyin | Ne olur |
|---|---|
| `enable autopilot` · `/autopilot:autopilot` | Başlatır. Bir günlük (log) varsa kaldığı yerden devam eder |
| `autopilot for 3 hours` · `autopilot until 8 am` | Bitiş zamanıyla başlatır; hook zamanında kapatır |
| Esc → `how much is left?` · `/autopilot:status` | Hazırlık yüzdesi, kalan süre aralık olarak, kalan ana bloklar, sizi bekleyenler, limitler. Çalışma sürer |
| `turn off autopilot` · `/autopilot:stop` | Tek başına `stop` yalnızca duraklatır (sonraki mesaj devam ettirir). Kaydeder, commit atar ve özetler: yapılanlar, gözden geçirilecek kararlar, sizi bekleyenler |
| `roll everything back` | Nelerin kaybolacağını gösterir, onayınızdan sonra `autopilot-start-…` etiketine döner. Kendi dalınıza dokunulmaz |
| `remove autopilot completely` | Hook'u kaldırır, durum satırınızı geri yükler ve dosyalarını siler |

Tetikleyici ifadeler İngilizce kalır. «autopilot» sözcüğü zorunludur: bu sözcüğü içermeyen ifadeler («kendin yap») onu başlatmaz; böylece kimse yanlışlıkla bitmeyen bir çalışma başlatamaz. Autopilot onay beklemesin diye izin modunu Shift+Tab ile değiştirin.

## Bir çalışma nasıl görünür

1. **Discover:** kodu okur, derleme ve testleri çalıştırır, 2–3 benzer projeyi kıyaslar, kalite kapılarını tespit eder.
2. **Bar:** bitmiş profesyonel bir ürün için 10–30 doğrulanabilir ölçüt.
3. **Mimari** projenin boyutuna göre; geri alması zor her karar için ADR'ler ve en az iki gerçek seçenek.
4. **Pre-mortem:** her yanıt plana bir madde olarak eklenir.
5. **Walking skeleton**, sonra **dikey dilimler**; her dilim commit'inden önce Definition of Done'ı karşılar.
6. Plan boşaldığında ve birkaç saatte bir **sıkı inceleme**. Art arda iki sıkı inceleme yalnızca ufak kusurlar bulursa autopilot kendini kapatır ve bunu dürüstçe söyler.

Her şey `.claude/autopilot/log.md` içinde tutulur; günlük bağlam sıkıştırmasından sağ çıkar, sonraki çalışma oradan devam eder.

## Abonelik limitleri

| Durum | Davranış |
|---|---|
| 5 saatlik limit ≥ %70 | Başlamaz. Çalışırken aşılırsa: mevcut değişikliği bitirir veya geri alır, commit atar ve sıfırlanma zamanını söyler |
| Haftalık limit ≥ %70 | Önce sorar; yalnızca `yes-yes-yes` (büyük/küçük harf, boşluk ve tire fark etmez) yanıtı bir çalışma için kilidi açar |
| Pazar günü veya haftalık sıfırlanmaya < 24 saat var | Haftalık kural uygulanmaz |
| Limit verisi yok (API anahtarı ile giriş, oturumun ilk saniyeleri) | Limit kuralları devre dışıdır; autopilot başlangıçta bunu söyler |

## Yapılandırma

İsteğe bağlı `~/.claude/autopilot.conf` dosyası (varsayılanlar gösterilmiştir):

| Ad | Varsayılan | Anlamı |
|---|---|---|
| `five_hour_limit` | `70` | 5 saatlik limit eşiği, %; `0` kuralı kapatır |
| `weekly_limit` | `70` | Haftalık limit eşiği, %; `0` kuralı kapatır |
| `weekly_free_days` | `7` | Haftalık kuralın uygulanmadığı günler, 1 = Pzt … 7 = Paz, boşlukla ayrılmış; boş = yok |
| `idle_limit` | `3` | Autopilot kapanmadan önce ilerlemesiz durdurma denemesi sayısı; `0` kapatır |
| `stale_minutes` | `30` | Sahip oturumun bu kadar dakika sessiz kalması onu yok sayar (yeni bir «enable autopilot» devralabilir); `0` = asla |
| `lang` | `en` | Panel dili (13 kod: `en` `ru` `zh-CN` `es` `pt-BR` `de` `fr` `it` `ja` `ko` `tr` `pl` `uk`; takma adlar `zh`, `pt`); durum satırı yalnızca `en` veya `ru` |

## Güvenlik

- **Geri döndürülemez hiçbir şey yok.** Push, dağıtım, proje dışında silme, satın alma veya mesaj yok. Bu tür adımlar günlükte «Waiting for you» altına düşer.
- **Geri alma ve dal.** Autopilot önce `autopilot/YYYYMMDD-HHMM` dalını oluşturur, *izlenen* dosyalardaki commit edilmemiş değişikliklerinizi orada «State before autopilot» olarak commit eder ve `autopilot-start-…` etiketini koyar. Özgün dalınıza dokunulmaz. Her adım yalnızca değişen dosyaların ayrı bir yerel commit'idir (asla `git add -A` değil).
- **Gerçek kimlik bilgisi yok.** Gerçek hesaplarınızı, API anahtarlarınızı, ücretli API'leri veya üretim sistemlerini kullanmaz ve küresel olarak hiçbir şey kurmaz. Uzun gözetimsiz çalışmalar için en güvenli yer bir konteyner veya VM'dir.
- **Dürüstlük.** Testleri veya kapıları zayıflatmak, doğrulamadan kutu işaretlemek ve hazırlık yüzdesini şişirmek açıkça yasaktır.
- **Boşa dönme koruması.** Üst üste üç ilerlemesiz durdurma denemesi autopilot'u kapatır.

Tam dokümantasyon: [README.md (İngilizce)](README.md).
