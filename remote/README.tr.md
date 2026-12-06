# Autopilot Remote — autopilot telefon uygulaması

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [**Türkçe**](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

[autopilot](../README.md)'ın ne yaptığını telefonunuzdan izleyin ve yönetin: geçerli adım, hazır olma durumu, son tarih, abonelik limitleri, sizi bekleyenler, tam günlük; ayrıca **Claude'a talimat gönderin** veya **çalışmayı durdurun**.

- **Android uygulaması** (APK, [GitHub Releases](https://github.com/Vobank/claude-code-autopilot/releases) sayfasında) veya **herhangi bir telefon tarayıcısı** (ana ekrana eklenebilir; iPhone'da ana ekran simgesinin kendi depolaması vardır, bu yüzden eşleştirme bağlantısını bir kez ona yapıştırın).
- **Bulut yok, hesap yok:** bilgisayarınızdaki küçük bir sunucu (Python 3.9+, yalnızca standart kütüphane) uygulamayı sunar ve yalnızca eşleştirilmiş telefonlara yanıt verir.
- **Çevrimdışı duyarlı:** Bilgisayara ulaşılamadığında uygulama son verileri tutar, en son ne zaman güncellendiğini söyler, giderek uzayan aralıklarla yeniden dener (Yeniden dene düğmesi hemen dener) ve gönderdiğiniz mesaj Claude alana kadar «sırada», sonra «iletildi» görünür.
- Bilgisayarın her yanıtı da imzalıdır; doğrulamayı geçemeyen yanıt gösterilmez («yanıt özgün değil»).
- **13 dilde** arayüz, açık ve koyu tema.

## Kurulum

```text
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot-remote@vobank
```

Ardından autopilot'un çalıştığı projede Claude'a **"start the autopilot phone app"** deyin (veya `/autopilot-remote:start` çalıştırın). Claude sunucuyu arka planda başlatır.

Claude Code eklentileri olmadan: `python3 remote/server/autopilot_remote.py --project /path/to/project` (Windows: `py remote\server\autopilot_remote.py --project C:\path\to\project`).

## Telefonu eşleştirme

1. Sunucu, bilgisayardaki tarayıcıda bir **eşleştirme sayfasını** kendiliğinden açar. Bu bir web adresi değil, özel bir yerel dosyadır: `<config>/autopilot-remote/pair.html`; sunucunun eşleştirme URL'si yoktur. Açmamak için `--no-browser` kullanın. `--local` ile ve `--host` olmadan QR kodları 127.0.0.1'i gösterir; telefonun taramasını istiyorsanız `--host` ayarlayın.
2. Telefon kamerasıyla **tarayıcı** QR kodunu (ilk olan) tarayın ve bağlantıyı tarayıcıda açın (aratmayın); simge için *Ana ekrana ekle* kullanabilirsiniz. **Android uygulaması** kodu “Android uygulaması kurulu” altında kapalıdır: önce APK'yı kurun (Releases sayfası → `autopilot-remote-<version>.apk`), yoksa web araması açılır.
3. Telefon ve bilgisayar aynı ağda olmalıdır. Windows'ta sorulduğunda Python'a **özel ağlar** için güvenlik duvarında izin verin.

Tüm telefonların eşleşmesini kaldırmak için sunucuyu durdurun ve `--new-token` ile yeniden başlatın.

## Neler yapabilirsiniz

| Telefonda | Bilgisayarda ne olur |
|---|---|
| Durumu görmek | `.claude/autopilot/on` ve `log.md` okunur; limitler `~/.claude/autopilot-usage` dosyasından alınır ve `autopilot.conf` içindeki `five_hour_limit` / `weekly_limit` ile karşılaştırılır |
| Talimat göndermek | Tek bir dosya yazılır: `<config>/autopilot-remote/inbox/<owner session id>/<time>-<rand>.msg` (projenin dışında, atomik olarak yazılır; en fazla 20 teslim edilmemiş, her biri 2000 karakter). Sahip oturumun bir sonraki durmasında, Stop hook'u hepsini sırayla ve bütün halde sizden gelen mesaj olarak Claude'a verir `.sent` olarak yeniden adlandırır ve başlattıkları turun bir sonraki durmasında siler (bu neden kaybolduysa, teslimden sonraki bir gün içinde yeni bir tur bunları “yeniden gönderildi” işaretiyle tekrar alır). |
| Durdurmak | `.claude/autopilot/stop` yazılır (autopilot panelindeki Stop'un kullandığı aynı dosya). Claude geçerli adımı bitirir, commit eder ve özetler. |
| Duraklat / Devam et | `.claude/autopilot/paused-user` dosyasını yazar veya siler. Claude mevcut adımı bitirip bekler; Devam et dosyayı siler. Claude zaten boştaysa bilgisayarda herhangi bir mesaj yazın. |
| Günlüğü açmak | `log.md` gösterilir (son 64 KB'a kadar) |

autopilot'ta **olmayan** bir oturumla konuşmak için resmi Claude uygulamasındaki Remote Control'ü kullanın. Autopilot Remote onu tek bakışta görülen bir panoyla tamamlar ve telefonda Claude hesabı olmadan çalışır.

## Evden uzakta

Sunucu yerel ağınızda düz HTTP konuşur. Her yerden erişmek için iki cihazı da [Tailscale](https://tailscale.com) üzerine alın (kişisel kullanım için ücretsiz, uçtan uca şifreli):

```bash
tailscale serve --bg 8787                                          # HTTPS at https://<pc>.<tailnet>.ts.net
python3 remote/server/autopilot_remote.py --project . --local --host https://<pc>.<tailnet>.ts.net
```

`--local` yalnızca bu bilgisayarda dinler (Tailscale serve oraya yönlendirir). `--host` hatırlanır ve bu adresi eşleştirme QR kodlarına koyar. Sunucuyu port yönlendirmeyle genel internete **açmayın**; bir tünel kullanıyorsanız (ör. Cloudflare Tunnel) onu ayrıca tünelin erişim denetimiyle koruyun.

## Kapalı PC’yi açma (isteğe bağlı, vobank-wake)

Kapalı bir bilgisayar telefona yanıt veremez. [vobank-wake](https://github.com/Vobank/vobank-wake) (`/plugin install wake@vobank`) ayrı bir programdır: evde sürekli açık duran küçük bir yardımcı (Raspberry Pi, eski Android telefon, NAS) Wake-on-LAN paketini gönderir. Eşleştirme bağlantısını (`vobank-wake://pair?...`, bir QR kodu yazdırır) Android uygulamasında aç; “Bilgisayara ulaşılamıyor” ekranında röle sayfasının kendisini açan bir **PC’yi aç** düğmesi belirir, imzalı istek orada yapılır; **Uyandırma rölesini unut** onu kaldırır. PWA yalnızca bundan söz eder (PWA’yı bilgisayar sunar); kullanmazsan hiçbir şey değişmez. Bir aktarıcı kayıtlıyken bilgisayar yanıt vermediğinde ana sayfada çıkan bant da **Bilgisayar kapalı mı? Aç** bağlantısını gösterir; bu, o ekranı açar. Evde sürekli açık bir cihaz yok mu? vobank-wake'in check-in modu (PC kapanmak yerine uykuya geçer) buna gerek duymaz; kendi telefon düğmesini `checkin enable` verir.

## Sunucu seçenekleri

| Seçenek | Anlamı |
|---|---|
| `--project DIR` | İzlenecek proje; birden fazla için tekrarlanabilir. `~/.claude/autopilot-remote.json` içindeki hatırlanan listeyi **değiştirir**. Varsayılan: hatırlanan liste, yoksa geçerli klasör |
| `--add-project DIR` | Hatırlanan listeye diğerlerini koruyarak bir proje ekler (start skill'i bunu kullanır) |
| `--port N` | Port (varsayılan 8787, hatırlanır) |
| `--local` | Yalnızca 127.0.0.1'de dinler (Tailscale serve veya tünel arkasında; hatırlanır); `--host` olmadan QR kodları 127.0.0.1'i gösterir |
| `--lan` | Yerel ağda yeniden dinler (hatırlanan `--local`'ı geri alır) |
| `--stop` | Bu bilgisayarda çalışan sunucuyu durdurur; proje eklemek için yeniden başlatın |
| `--host NAME` | Eşleştirme bağlantıları için adres: bir ad/IP veya `https://pc.tailnet.ts.net` gibi tam bir origin (hatırlanır) |
| `--new-token` | Yeni bir token verir; eşleştirilmiş her telefonun yeniden eşleşmesi gerekir |
| `--no-browser` | Eşleştirme sayfasını otomatik açmaz (dosya yine de yazılır) |
| `--autostart on\|off\|status` | Sunucuyu oturum açılırken başlatır; bilgisayar açıkken telefon sayfası her zaman çalışır (`on`, yönetici yetkisi gerekmez); `off` kaldırır, `status` gösterir. Bir projenin en az bir kez başlatılmış olması gerekir (`/autopilot-remote:start`) |

## Güvenlik

- **Token ağ üzerinden asla gitmez.** Rastgele 256 bitlik bir token (`~/.claude/autopilot-remote.json`, kip 600) eşleştirme QR kodu aracılığıyla yalnızca bir kez paylaşılır (URL parçasında; tarayıcılar bunu asla göndermez veya kaydetmez). Bundan sonra her API çağrısı imzalanır: `X-AR-Time`, `X-AR-Nonce` ve `X-AR-Sig` (HMAC-SHA256) başlıkları. Bir istek imzalandıktan sonra 120 sn geçerlidir ve her nonce yalnızca bir kez kabul edilir; Wi-Fi'ı dinleyen biri token'ı değil imzaları görür, istekleri ne yeniden oynatabilir ne de değiştirebilir.
- **Şifrelenmemiştir, bunun farkında olun.** Durum, günlük metni ve talimatlarınız LAN'da düz HTTP olarak gider ve Wi-Fi'ı dinleyen biri tarafından okunabilir. Güvenmediğiniz ağlarda Tailscale (şifreli) kullanın.
- **Denetlemediğiniz ağlarda tarayıcı yerine Android uygulamasını kullanın.** Android uygulaması web uygulamasının kendi kopyasını taşır ve token'ı özel depolamasında tutar; tarayıcı/ana ekran sürümü kodunu bilgisayarın adresinden yükler ve token'ı o adresin tarayıcı depolamasında tutar: telefon sonradan aynı adreste başka bir makinenin yanıt verdiği farklı bir ağa katılırsa (otel Wi-Fi'ı) veya Wi-Fi'ınızdaki biri bilgisayarı taklit ederse, o makine kendi sayfasını sunup token'ı okuyabilir. Evden uzakta tarayıcı sürümü için `tailscale serve` üzerinden HTTPS kullanın; güvenilmeyen ağlarda şüphe varsa `--new-token` ile iptal edin.
- **Eşleştirme uç noktası yok.** Sunucu `<config>/autopilot-remote/pair.html` dosyasını özel yerel dosya olarak yazar ve açar; `/pair` ve `/pair/info` yoktur, bu yüzden bir ters vekil veya tünel token'ı sızdıramaz.
- **Hız sınırlama:** yalnızca başarısız imzalar sayılır (adres başına 10 dakikada 20); geçerli bir imza asla kilitlenmez. En fazla 32 bağlantı (adres başına 8), istek gövdesi en fazla 16 KB.
- **Talimatlar projenin dışında durur:** `<config>/autopilot-remote/inbox/<session id>/*.msg`, mesaj başına bir dosya, atomik yazılır; en fazla 20 teslim edilmemiş, 2000 karakter. Proje içindeki hiçbir şey telefon mesajı olarak değerlendirilmez, bu yüzden klonlanmış bir depo mesaj yerleştiremez.
- **Dar yazma yüzeyi:** sunucu yalnızca bu mesaj dosyalarını ve `stop`, `paused-user` dosyasını yazar (belirttiğiniz projelerde, yalnızca autopilot çalışırken). Asla komut çalıştırmaz ve başka dosya okumaz.
- **Talimatlar tasarım gereği güvenilen girdidir:** token'a sahip olan, tıpkı sohbete yazar gibi Claude'a ne yapacağını söyleyebilir. Eşleştirme sayfasına ve `~/.claude/autopilot-remote.json` dosyasına parola gibi davranın; `--new-token` tüm telefonları iptal eder.

Tam belgeler: [README.md (İngilizce)](README.md)

**Oturum görünümü**: her proje kartındaki salt okunur «Oturum (canlı)» bölümü (`GET /api/session`, açıkken 3 sn'de bir yenilenir) Claude'un terminalde ne yaptığını gösterir: istemlerin, Claude'un yanıtları ve her araç çağrısı için bir satır (ad ve açıklama). Sırların bulunduğu komut çıktıları, dosya içerikleri ve araç girdileri bilerek gösterilmez; belirgin anahtarlar maskelenir. Elden geleni yapılır: Claude’un kendi yanıtları dosya içeriklerinden alıntı yapabilir. Büyük bir birikimde (400'den fazla yeni girdi) sunucu ek sayfa olmadan yalnızca en yeni 400 girdiyi döndürür ve sayfa «(önceki girdiler atlandı)» satırını gösterir.
