# Pardus Ağ Tanılama Aracı

Pardus için Bash ile yazılmış bir ağ tanılama aracı. "İnternet çalışmıyor" sorununu adım adım
daraltıp nedenini söyleyen bir sihirbazı vardır. Bunun yanında makinenin ağ bilgilerini gösterir, bir sunucu
listesinin erişilebilirliğini (ping), isim çözümlemesini (DNS) ve portlarını kontrol eder, makinede
dinlenen portları ve bunları kullanan programları listeler, sonuçları tarihli rapor dosyalarına yazar
ve rapor üretimini cron ile zamanlar.

Araç üç kipte çalışır: **grafik arayüz** (yad; kurulu değilse Zenity), **terminal arayüzü**
(whiptail) ve arayüzsüz **komut satırı**. Üç kip de aynı fonksiyonları (`lib/`) kullanır; ağ işlerini yapan kod bir kez yazılmıştır.

> BLM0365 Linux Araçları ve Kabuk Programlama dersi, 2026-2027 Güz dönemi projesi.
> Seçilen modül: **3.6 Ağ Tanılama Aracı**. Geliştirme süreci: [PLAN.md](PLAN.md)

**Tanıtım videosu:** [YouTube'da izle](https://youtu.be/-XJHg73ULB8) (kurulum, komut satırı, terminal arayüzü ve grafik arayüz)

## İçindekiler

- [Özellikler](#özellikler)
- [Kurulum](#kurulum)
- [Kullanım](#kullanım)
- [Ekran görüntüleri](#ekran-görüntüleri)
- [Ayarlar](#ayarlar)
- [Sunucu listesi](#sunucu-listesi)
- [Zamanlama (cron)](#zamanlama-cron)
- [Çıkış kodları ve günlük](#çıkış-kodları-ve-günlük)
- [Proje yapısı](#proje-yapısı)
- [Zorunlu özellikler tablosu](#zorunlu-özellikler-tablosu)
- [Test](#test)

## Özellikler

- **İnternet sorunu tanılama sihirbazı:** bağlantıyı en alttan başlayarak 7 adımda kontrol eder
  (arayüz ve IP → ağ geçidi → ağ geçidine erişim → dış ağ → DNS tanımı → isim çözümleme → HTTPS).
  İlk başarısız adımda durur ve soruna göre öneri verir. Ping'i engelleyen modem ve ağlar
  arıza sayılmaz: ping yanıtı yoksa dış ağ TCP 443 ile denenir.
- **Grafik arayüz (yad):** simgelerden oluşan, pencereyle birlikte büyüyen bir ana panel; panelin üstünde IP adresi, ağ
  geçidi, internet bağlantısı ve otomatik raporun anlık durumu. Sonuçlar renkli tablolarda gösterilir
  (erişilebilir yeşil, sorunlu kırmızı, yavaş turuncu); sunucuların ortalama gecikmesi yavaşlık
  eşiğine göre çubukla çizilir. yad kurulu değilse aynı işlemler Zenity pencereleriyle yapılır.
- **Ağ bilgileri:** arayüzler ve IPv4 adresleri, varsayılan ağ geçidi, DNS sunucuları
  (systemd-resolved kullanılıyorsa gerçek sunucular `resolvectl`'den okunur).
- **Sunucu kontrolü:** listedeki her sunucu için isim çözümleme (`host`; çözemezse `dig`), ping ile gecikme
  istatistikleri (en düşük / ortalama / en yüksek, paket kaybı) ve TCP port kontrolü (`nc`). İsim
  çözülemezse ping ve port denenmez, "atlandı" olarak işaretlenir. Ortalama gecikmesi `YAVAS_ESIK`'i
  aşan sunucu `[ !! ]` ile "yavaş" olarak işaretlenir; erişilebilir sayılır, yalnızca uyarıdır.
  Ping'e yanıt vermeyen ama portuna ya da web adresine bağlanılabilen sunucular (ör. `pardus.org.tr`)
  çalışıyor sayılır: ping satırı başarısız değil "ping engelli olabilir" uyarısı olur.
  DNS satırında `dig` ile yanıtı veren DNS sunucusu ve sorgu süresi, çözülemeyen adlarda yanıt
  durumu (ör. `NXDOMAIN`: böyle bir ad yok) gösterilir. `localhost` gibi `/etc/hosts`'ta tanımlı adlar
  DNS'e sorulmadan oradan çözülür.
- **Web ve SSL sertifikası kontrolü:** sunucu listesine adres yerine web adresi yazılabilir
  (`https://ornek.com/saglik`). Port açık olsa da sitenin çalışmadığı durumları yakalamak için HTTP durum
  kodu ve yanıt süresi (`curl`), https adreslerinde SSL sertifikasının bitiş tarihi ve kalan gün sayısı
  (`openssl`) kontrol edilir. 404 / 500 gibi hata kodları, süresi dolmuş, kendinden imzalı ya da başka
  bir ada verilmiş sertifikalar başarısız sayılır. Yanıtı `HTTP_ESIK`'ten yavaş olan ya da bitmesine
  `SERTIFIKA_GUN`'den az kalan sertifikalar `[ !! ]` ile "uyarı" olarak işaretlenir; böylece
  sertifikanın habersizce dolması cron raporundan ve bildirimden önceden görülür.
- **Dinlenen portlar:** `ss` ile TCP/UDP portları ve programlar. Root olmadan başka kullanıcıların
  programları görünmediği için uyarı verilir. `IZINLI_PORTLAR` listesinde olmayan ve dışarıya açık
  bir port `[ !! ]` ile işaretlenir (ör. unutulmuş bir `8080`). Yalnızca bu makineden erişilebilen
  portlar (`[yerel]`) ve her açılışta numarası değişen geçici UDP soketleri (`[geçici]`) uyarı vermez.
- **Rapor:** ağ bilgileri, sunucu bazında başarılı / başarısız özeti ve ayrıntılı sonuçlar
  `raporlar/rapor-YYYYMMDD-HHMMSS.txt` dosyasına yazılır.
- **Rapor karşılaştırma ve bildirim:** her rapor bir öncekiyle karşılaştırılır; durumu değişen
  (ör. `cloudflare: BAŞARILI → BAŞARISIZ (PING)`), listeye eklenen ve listeden çıkarılan sunucular rapora
  yazılır. Değişiklik varsa masaüstü bildirimi gösterilir; cron ile üretilen raporlarda da çalışır.
- **Erişim geçmişi:** her raporun sunucu sonuçları `raporlar/gecmis.csv` dosyasına eklenir. `--gecmis`
  son 24 saatin, 7 günün ya da 30 günün özetini çıkarır: sunucu başına erişilebilirlik yüzdesi, ortalama
  ping gecikmesi, kesinti sayısı ve son kesintinin ne zaman başlayıp ne kadar sürdüğü ("dün gece site ne
  zaman, ne kadar süre çöktü?"). Cron düzenli rapor ürettiği için geçmiş kendiliğinden birikir;
  `GECMIS_GUN`'den eski ölçümler silinir. CSV olduğu için tablolama programlarında da açılabilir.
- **Cron:** rapor üretimini 1-59 dakikada bir çalışacak şekilde ekleme, değiştirme, kaldırma.
  Kullanıcının crontab'ındaki diğer görevlere dokunulmaz.
- **GUI:** liste kontrolünde kaç sunucunun bittiğini gösteren ilerleme çubuğu, dosya seçme penceresi,
  tek sunucu formu, cron aralığı için kaydırma çubuğu. İptal edilen kontrolün `ping`/`nc` süreçleri de durdurulur.
- **TUI:** whiptail menüleri; pencereler içeriğe göre boyutlanır, uzun çıktılar kaydırılabilir.
- **Hata kontrolü:** eksik bağımlılıkta kurulacak Pardus paketinin adı, hatalı girdide (IP, alan adı,
  port, dakika) anlaşılır mesaj, arayüzlerde hatalar pencere içinde gösterilir.
- **Türkçe locale uyumu:** `tr_TR.UTF-8`'de `[a-z]` aralığı `i` harfini kapsamadığı için harfler
  desenlerde tek tek yazılır ve sıralama `LC_COLLATE=C` ile sabitlenir; terminal ve cron aynı sonucu verir.

## Kurulum

Pardus 25 (Debian 13 tabanlı) üzerinde denenmiştir.

**1. Bağımlılıklar**

| Komut | Pardus paketi | Ne için |
| --- | --- | --- |
| `ip`, `ss` | `iproute2` | ağ bilgileri, dinlenen portlar |
| `ping` | `iputils-ping` | erişilebilirlik |
| `host`, `dig` | `bind9-dnsutils` | isim çözümleme; `dig` ayrıca DNS sunucusu ve sorgu süresi |
| `nc` | `netcat-openbsd` | port kontrolü |
| `curl` | `curl` | web adreslerinde HTTP durum kodu ve yanıt süresi |
| `openssl` | `openssl` | https adreslerinde SSL sertifikası kontrolü |
| `crontab` | `cron` | zamanlama |
| `whiptail` | `whiptail` | terminal arayüzü (`--tui`) |
| `yad` | `yad` | grafik arayüz (`--gui`), renkli tablolar ve ana panel |
| `zenity` | `zenity` | grafik arayüz için yedek (yad kurulu değilse) |

Masaüstü bildirimi için `notify-send` (`libnotify-bin`) varsa o, yoksa GNOME ile gelen `gdbus`
kullanılır; ikisi de yoksa bildirim gönderilmez, yalnızca loga yazılır. `curl` ve `openssl` yalnızca
listede web adresi varsa gerekir; kurulu değilse o kontroller "atlandı" olarak işaretlenir.

Pardus'ta çoğu kurulu gelir. Eksikleri tek komutla kurmak için:

```bash
sudo apt install iproute2 iputils-ping bind9-dnsutils netcat-openbsd curl openssl cron whiptail yad zenity
```

Araç her çalıştığında gereken komutları kontrol eder; eksik varsa hangi paketin kurulacağını söyler:

```
HATA: Eksik bağımlılık: nc. Kurmak için: sudo apt install netcat-openbsd
```

**2. Projeyi indirme**

```bash
git clone https://github.com/Ervanurb/pardus-ag-tanilama.git
cd pardus-ag-tanilama
chmod +x agtani.sh
```

Ek kurulum gerekmez; `logs/` ve `raporlar/` dizinleri ilk çalıştırmada oluşturulur.

## Kullanım

```
./agtani.sh <parametre>

Kipler:
  --gui                 Grafik arayüzü açar (yad kuruluysa yad, değilse Zenity)
  --tui                 Terminal arayüzünü (whiptail) açar

Komut satırı işlemleri:
  --bilgi               IP adresi, ağ geçidi ve DNS bilgilerini gösterir
  --kontrol [dosya]     Sunucu listesini kontrol eder (ping, DNS, port, web)
  --portlar             Dinlenen portları ve programları listeler
  --sihirbaz            İnternet sorununu adım adım tanılar (IP, ağ geçidi, dış ağ, DNS, web)
  --rapor [dosya]       Kontrol sonuçlarını rapor dosyasına yazar (geçmişe de eklenir)
  --gecmis [gün]        Son günlerin erişim geçmişi: erişilebilirlik yüzdesi, son kesinti (varsayılan 7)
  --cron-ekle <dakika>  Rapor üretimini belirtilen aralıkla cron'a ekler
  --cron-kaldir         Rapor görevini cron'dan kaldırır
  --cron-durum          Rapor görevinin cron'da tanımlı olup olmadığını gösterir

Diğer:
  -h, --yardim          Bu yardımı gösterir
  --ayarlar             Geçerli ayarları gösterir
  -v, --surum           Sürüm bilgisini gösterir
```

Örnekler:

```bash
./agtani.sh --gui                       # grafik arayüz
./agtani.sh --tui                       # terminal arayüzü
./agtani.sh --sihirbaz                  # internet neden çalışmıyor?
./agtani.sh --kontrol                   # sunucular.txt'yi kontrol et
./agtani.sh --kontrol ~/sunucularim.txt # başka bir liste
sudo ./agtani.sh --portlar              # bütün programların adlarıyla
./agtani.sh --cron-ekle 15              # her 15 dakikada bir rapor
./agtani.sh --gecmis                    # son 7 günde hangi sunucu ne kadar erişilebilirdi?
./agtani.sh --gecmis 30                 # son 30 gün
```

Grafik arayüz yad kuruluysa yad ile, değilse Zenity ile açılır. Hangisinin kullanılacağı
`AGTANI_GUI` ile seçilebilir:

```bash
AGTANI_GUI=zenity ./agtani.sh --gui     # yad kurulu olsa da Zenity arayüzü
```

yad panelindeki her simge (tek tıklamayla) kendi penceresini ayrı bir süreçte açar (`agtani.sh --gui-ekran <ekran>`);
panel açık kalır, "Durumu yenile" ile üstteki özet yeniden hesaplanır.

`--sihirbaz` çıktısı (bağlantı çalışırken):

```
[ OK ]  1. Arayüz ve IP adresi: enp0s3 10.0.2.15/24
[ OK ]  2. Varsayılan ağ geçidi: 10.0.2.2 (enp0s3)
[ OK ]  3. Ağ geçidine erişim: 10.0.2.2 yanıt veriyor, ortalama 0.509 ms
[ OK ]  4. Dış ağa (internete) erişim: 1.1.1.1 yanıt veriyor, ortalama 19.715 ms
[ OK ]  5. DNS sunucusu tanımı: 8.8.8.8, 1.1.1.1
[ OK ]  6. İsim çözümleme (DNS): pardus.org.tr → 193.140.63.90
[ OK ]  7. Web bağlantısı (HTTPS): pardus.org.tr:443 bağlantısı kuruldu

Sonuç: İnternet bağlantısı çalışıyor.
```

DNS sunucuları yanıt vermediğinde:

```
[ OK ]  5. DNS sunucusu tanımı: 192.168.1.1
[HATA]  6. İsim çözümleme (DNS): pardus.org.tr çözülemedi
[ -- ]  7. Web bağlantısı (HTTPS): önceki adım başarısız

Teşhis: İnternete çıkılabiliyor ama DNS sunucuları yanıt vermiyor. Ağ ayarlarında başka bir DNS
sunucusu deneyin (ör. 1.1.1.1 ya da 8.8.8.8).
```

`--portlar` çıktısı (izinli portlar 22,53,631,5353 iken):

```
DURUM    PROTO  PORT    ADRES                      PROGRAM
[ OK ]   tcp    22      0.0.0.0                    sshd
[ OK ]   tcp    631     127.0.0.1                  cupsd
[ OK ]   udp    5353    0.0.0.0                    avahi-daemon
[ !! ]   tcp    8080    0.0.0.0                    python3
[geçici] udp    44914   0.0.0.0                    -

UYARI: 1 beklenmeyen port dışarıya açık: 8080/tcp
İzinli portlar: 22,53,631,5353 (agtani.conf → IZINLI_PORTLAR)
[yerel]: yalnızca bu makineden erişilebilir · [geçici]: UDP geçici port aralığı (32768-60999)
```

`--kontrol` çıktısı (kısaltılmış):

```
DURUM   SUNUCU         ADRES                  KONTROL    AYRINTI
[ -- ]  google-dns     8.8.8.8                DNS        IP adresi verilmiş
[ OK ]  google-dns     8.8.8.8                PING       min/ort/maks 21.9/24.7/28.3 ms
[ OK ]  google-dns     8.8.8.8                PORT 53    açık
[ -- ]  uzak-sunucu    203.0.113.10           DNS        IP adresi verilmiş
[ !! ]  uzak-sunucu    203.0.113.10           PING       yavaş, min/ort/maks 251.3/312.4/402.8 ms (eşik 200)
[ OK ]  pardus         pardus.org.tr          DNS        193.140.63.90 (DNS 8.8.8.8, 24 ms)
[ !! ]  pardus         pardus.org.tr          PING       yanıt yok, ping engelli olabilir (TCP bağlantısı kuruldu)
[ OK ]  pardus         pardus.org.tr          PORT 443   açık
[HATA]  olmayan-alan   olmayan.invalid        DNS        isim çözülemedi (NXDOMAIN, DNS 8.8.8.8)
[ -- ]  olmayan-alan   olmayan.invalid        PING       isim çözülemedi
[ OK ]  github-web     github.com             HTTPS      200, 591 ms
[ OK ]  github-web     github.com             SSL        geçerli, 44 gün kaldı (bitiş 2027-01-28)

Özet: 10 başarılı, 1 yavaş, 1 uyarı, 2 başarısız, 5 atlandı
```

Web adreslerinde karşılaşılabilecek diğer sonuçlar:

```
[HATA]  site           ornek.com              HTTPS      /saglik: 500 sunucu hatası, 87 ms
[ OK ]  eski-adres     ornek.com              HTTP       301 yönlendirme, 66 ms → https://ornek.com/
[ !! ]  magaza         magaza.ornek.com       SSL        9 gün kaldı (bitiş 2026-12-23, eşik 14 gün)
[HATA]  test           test.ornek.com         SSL        kendinden imzalı, bitiş 2027-06-01
[HATA]  eski           eski.ornek.com         SSL        süresi dolmuş (bitiş 2026-11-02)
```

`--gecmis` çıktısı (cron her 30 dakikada bir rapor üretirken):

```
Erişim geçmişi: son 7 gün, 97 rapor (/home/kullanici/pardus-ag-tanilama/raporlar/gecmis.csv)

SUNUCU           ERİŞİM  ÖLÇÜM  ORT. PING KESİNTİ  SON KESİNTİ
google-dns       100.0%     97    22.3 ms       0  -
pardus            94.8%     97          -       2  14.12 12:36 → 14:06 (1 sa 30 dk)
yerel-ssh         95.9%     97     0.1 ms       1  14.12 16:06 → sürüyor (1 sa 30 dk)

ERİŞİM: sorunsuz ölçümlerin oranı · KESİNTİ: art arda başarısız ölçüm dizisi sayısı
```

Raporun sunucu özeti ve önceki rapora göre değişiklikler bölümü:

```
== Sunucu Özeti ==
  google-dns     8.8.8.8                BAŞARILI
  uzak-sunucu    203.0.113.10           YAVAŞ (PING ort. 312.4 ms)
  cloudflare     1.1.1.1                BAŞARILI
  pardus         pardus.org.tr          UYARI (ping engelli)
  yerel-ssh      127.0.0.1              BAŞARISIZ (PORT 22)
  olmayan-alan   olmayan.invalid        BAŞARISIZ (DNS)
  magaza         magaza.ornek.com       UYARI (SSL bitişine 9 gün)

  7 sunucudan 5 tanesi erişilebilir, 2 tanesinde sorun var.
  Erişilebilenlerden 1 tanesi yavaş (ortalama ping eşiği aşıyor).
  Erişilebilenlerden 2 tanesinde uyarı var (ping engelli, yavaş web yanıtı ya da bitmek üzere olan sertifika).

== Önceki Rapora Göre Değişiklikler ==
  Önceki rapor: rapor-20261211-103329.txt
  - cloudflare: BAŞARILI → BAŞARISIZ (PING)
  - yerel-ssh: BAŞARISIZ (PORT 22) → BAŞARILI
  - olmayan-alan: listeye eklendi (BAŞARISIZ (DNS))
```

## Ekran görüntüleri

**Grafik arayüz (yad)**

| Ana panel | Sunucu kontrolü (liste ya da tek sunucu) | Sonuç (renkli tablo, gecikme çubukları) |
| --- | --- | --- |
| ![GUI ana menü](docs/gui-ana-menu.png) | ![GUI sunucu kontrolü formu](docs/gui-sunucu-formu.png) | ![GUI sonuç](docs/gui-sonuc.png) |

**Terminal arayüzü (whiptail)**

| Ana menü | Sunucu kontrolü | Hata penceresi |
| --- | --- | --- |
| ![TUI ana menü](docs/tui-ana-menu.png) | ![TUI kontrol](docs/tui-kontrol.png) | ![TUI hata](docs/tui-hata.png) |

**Komut satırı**

![CLI kontrol](docs/cli-kontrol.png)

## Ayarlar

Ayarlar [agtani.conf](agtani.conf) dosyasından okunur. Öncelik sırası:
**varsayılan < agtani.conf < `AGTANI_<AYAR>` ortam değişkeni**.

| Ayar | Varsayılan | Açıklama |
| --- | --- | --- |
| `SUNUCU_LISTESI` | `sunucular.txt` | kontrol edilecek sunucuların listesi |
| `ZAMAN_ASIMI` | `3` | ping, nc ve DNS için saniye cinsinden zaman aşımı |
| `PING_SAYISI` | `3` | her sunucuya gönderilecek ping paketi sayısı |
| `YAVAS_ESIK` | `200` | ortalama ping gecikmesi bu kadar milisaniyeyi aşan sunucu "yavaş" sayılır |
| `RAPOR_DIZINI` | `raporlar` | raporların yazılacağı dizin |
| `LOG_DOSYASI` | `logs/agtani.log` | günlük dosyası |
| `BILDIRIM` | `evet` | rapor bir öncekine göre değişince masaüstü bildirimi (`evet` / `hayır`) |
| `IZINLI_PORTLAR` | `22,53,631,5353` | dinlenmesine izin verilen portlar; boş bırakılırsa port uyarısı yapılmaz |
| `HTTP_ESIK` | `2000` | web adreslerinde yanıtı bu kadar milisaniyeden uzun süren istek uyarı verir |
| `SERTIFIKA_GUN` | `14` | SSL sertifikasının bitmesine bu kadar günden az kalınca uyarı verilir |
| `GECMIS_DOSYASI` | `raporlar/gecmis.csv` | her raporun sonuçlarının eklendiği erişim geçmişi |
| `GECMIS_GUN` | `30` | geçmişte bu kadar günden eski ölçümler silinir |

Göreli yollar proje dizinine göre çözülür (cron başka dizinden çalıştırdığında da doğru yer bulunur).
Sayı olması gereken bir ayara, `BILDIRIM`'e ya da `IZINLI_PORTLAR`'a hatalı değer yazılırsa uyarı verilip varsayılan kullanılır.

```bash
AGTANI_ZAMAN_ASIMI=5 ./agtani.sh --kontrol    # tek seferlik
AGTANI_AYAR=/yol/baska.conf ./agtani.sh --gui # başka bir ayar dosyası
```

## Sunucu listesi

[sunucular.txt](sunucular.txt) her satırda bir sunucu içerir: `ad adres [port1,port2,...]`

```
google-dns     8.8.8.8          53
cloudflare     1.1.1.1          53,443
pardus         pardus.org.tr    80,443
yerel-ssh      127.0.0.1        22
olmayan-alan   olmayan.invalid
github-web     https://github.com/
```

- `#` ile başlayan satırlar ve boş satırlar atlanır.
- Adres IPv4 ya da alan adı olabilir; port yazılmazsa yalnızca DNS ve ping kontrol edilir.
- Adres yerine web adresi yazılabilir: `https://ornek.com/saglik`, `http://192.168.1.1:8080/`.
  Makine adı DNS ve ping ile kontrol edildikten sonra HTTP isteği gönderilir; https ise SSL sertifikası
  da denetlenir. Port belirtilmezse http için 80, https için 443 kullanılır. Yönlendirmeler izlenmez,
  301/302 yanıtı da sunucunun çalıştığını gösterir.
- Hatalı satırlar (geçersiz IP, 65535'ten büyük port, eksik alan) satır numarasıyla uyarılıp atlanır:
  `UYARI: sunucular.txt satır 6 atlandı: geçersiz port '70000'`

## Zamanlama (cron)

```bash
./agtani.sh --cron-ekle 30   # her 30 dakikada bir rapor üret
./agtani.sh --cron-durum     # tanımlı mı, kaç dakikada bir?
./agtani.sh --cron-kaldir    # görevi kaldır
```

Eklenen satır kullanıcının crontab'ına yazılır ve sondaki `# agtani-rapor` işaretinden tanınır:

```
*/30 * * * * "/home/kullanici/pardus-ag-tanilama/agtani.sh" --rapor >/dev/null 2>> ".../logs/agtani.log" # agtani-rapor
```

- Aynı görev iki kez eklenmez; yeniden eklemek yalnızca aralığı değiştirir.
- Crontab'daki diğer görevler korunur.
- Her rapor bir öncekiyle karşılaştırılır. Bir sunucunun durumu değişirse (düşerse ya da düzelirse)
  masaüstüne bildirim gelir. Cron'da oturum veri yolu (D-Bus) adresi tanımlı olmadığı için araç onu
  `/run/user/<kullanıcı no>/bus` konumundan bulur. Bildirim istemezseniz: `BILDIRIM=hayır`.
- Her raporun sonuçları erişim geçmişine (`raporlar/gecmis.csv`) eklenir; `--gecmis` ile hangi sunucunun
  ne kadar süre erişilemediği görülür.
- Cron kısa bir `PATH` ile çalıştığı için betik mutlak yolla çağrılır ve `sbin` dizinleri `PATH`'e eklenir.

## Çıkış kodları ve günlük

| Kod | Anlamı |
| --- | --- |
| 0 | başarılı |
| 1 | en az bir sunucu kontrolü başarısız, sihirbaz sorun buldu ya da beklenmeyen port açık (cron ve betikler bunu kullanabilir) |
| 2 | hatalı girdi (bilinmeyen parametre, geçersiz değer, olmayan dosya, terminal / masaüstü yok) |
| 3 | eksik bağımlılık |
| 4 | yetki sorunu (dosya okunamıyor / yazılamıyor) |

Her çalıştırma `logs/agtani.log` dosyasına tarihli satırlar ekler (`>>`); çalıştırılan komutların
hata çıktıları da aynı dosyaya yönlendirilir (`2>>`):

```
2026-12-06 21:41:00 [BILGI] Terminal arayüzü açıldı
2026-12-06 21:41:05 [BILGI] Dinlenen portlar listelendi (5 satır)
2026-12-06 21:18:00 [BILGI] GUI: sunucu kontrolü kullanıcı tarafından iptal edildi
2026-12-06 21:40:31 [UYARI] olmayan-alan (olmayan.invalid): isim çözülemedi
```

## Proje yapısı

```
pardus-ag-tanilama/
├─ agtani.sh          # giriş noktası: parametreleri ayrıştırır, kipi seçer
├─ agtani.conf        # ayarlar
├─ sunucular.txt      # kontrol edilecek sunucu listesi
├─ lib/
│  ├─ common.sh       # log, hata, ayar okuma, bağımlılık ve yetki kontrolü
│  ├─ core.sh         # ağ işlevleri: doğrulama, ağ bilgileri, sunucu ve port kontrolleri
│  ├─ web.sh          # web adresi: HTTP durum kodu ve yanıt süresi, SSL sertifikası
│  ├─ rapor.sh        # tarihli rapor, sunucu özeti, önceki raporla karşılaştırma
│  ├─ gecmis.sh       # erişim geçmişi: CSV'ye ekleme, erişilebilirlik ve kesinti hesabı
│  ├─ cron.sh         # cron'a ekleme / kaldırma / durum
│  ├─ sihirbaz.sh     # internet sorunu tanılama sihirbazı
│  └─ arayuz.sh       # TUI ve GUI'nin ortak yardımcıları
├─ ui/
│  ├─ tui.sh          # whiptail ekranları
│  ├─ yad.sh          # yad ana paneli ve ekranları (grafik arayüz)
│  └─ gui.sh          # Zenity ekranları (yad yoksa grafik arayüz)
├─ docs/              # ekran görüntüleri
├─ logs/              # çalışma günlüğü (repoya girmez)
└─ raporlar/          # üretilen raporlar ve gecmis.csv (repoya girmez)
```

Arayüzler ağ işlerini kendileri yapmaz. `lib/arayuz.sh`'deki `arayuz_calistir`, `lib/` fonksiyonlarını
alt kabukta çalıştırıp çıktıyı ve hataları ayrı dosyalara alır; böylece bir hata (`hata_ver` → `exit`)
arayüzü kapatmaz, mesaj whiptail / yad / Zenity hata penceresinde gösterilir.

## Zorunlu özellikler tablosu

Satır numaraları bu sürümdeki kodu gösterir; bağlantılar ilgili satırı açar.

| No | Özellik | Dosya ve satır |
| --- | --- | --- |
| 1 | Üç çalışma kipi, parametreyle seçim | Kip seçimi `case`: [agtani.sh:134](agtani.sh#L134) (`--gui` [135](agtani.sh#L135), `--tui` [160](agtani.sh#L160), CLI [169](agtani.sh#L169)'ten itibaren) · GUI: yad [ui/yad.sh:673](ui/yad.sh#L673) (seçim [agtani.sh:40](agtani.sh#L40)), Zenity [ui/gui.sh:357](ui/gui.sh#L357) · TUI: [ui/tui.sh:286](ui/tui.sh#L286) |
| 2 | Cron ile zamanlama | Ekle: [lib/cron.sh:36](lib/cron.sh#L36) (cron satırı [46](lib/cron.sh#L46)) · Kaldır: [lib/cron.sh:59](lib/cron.sh#L59) · Durum: [lib/cron.sh:77](lib/cron.sh#L77) |
| 3 | Tarihli log (`>>`, `2>>`) | `log_yaz`: [lib/common.sh:37](lib/common.sh#L37), `>>` [47](lib/common.sh#L47) · `2>>` örnekleri: [lib/core.sh:66](lib/core.sh#L66), [lib/core.sh:462](lib/core.sh#L462), [lib/cron.sh:30](lib/cron.sh#L30) |
| 4 | En az 3 fonksiyon | 174 fonksiyon; örn. `ip_gecerli_mi` [lib/core.sh:12](lib/core.sh#L12), `sunucu_kontrol` [lib/core.sh:247](lib/core.sh#L247), `rapor_olustur` [lib/rapor.sh:116](lib/rapor.sh#L116) |
| 5 | `if`, `case`, döngü | `if`/`elif`: [lib/common.sh:141](lib/common.sh#L141)-[151](lib/common.sh#L151) · `case`: [agtani.sh:134](agtani.sh#L134), [lib/core.sh:434](lib/core.sh#L434) · `while read`: [lib/core.sh:391](lib/core.sh#L391) · `for`: [lib/core.sh:290](lib/core.sh#L290), sihirbaz adımları [lib/sihirbaz.sh:134](lib/sihirbaz.sh#L134) |
| 6 | Bash dizisi | [lib/common.sh:31](lib/common.sh#L31) (`AYAR_ANAHTARLARI`), ilişkisel dizi [lib/common.sh:175](lib/common.sh#L175) (`PAKET_ADI`), diziye ekleme [lib/common.sh:201](lib/common.sh#L201), satırdan dizi [lib/core.sh:407](lib/core.sh#L407), sihirbaz adım dizisi [lib/sihirbaz.sh:10](lib/sihirbaz.sh#L10) ve ilişkisel diziler [lib/sihirbaz.sh:12](lib/sihirbaz.sh#L12), [23](lib/sihirbaz.sh#L23), izinli portlar için `local -A` [lib/core.sh:494](lib/core.sh#L494) |
| 7 | En az 3 komutluk pipe zinciri | `ss \| awk \| sed \| sort`: [lib/core.sh:462](lib/core.sh#L462)-[470](lib/core.sh#L470) · `resolvectl \| grep \| sort`: [lib/core.sh:84](lib/core.sh#L84)-[86](lib/core.sh#L86) · `printf \| grep \| sort \| tail` (önceki rapor): [lib/rapor.sh:85](lib/rapor.sh#L85) |
| 8 | Düzenli ifade (grep / sed / awk) | IPv4 `=~`: [lib/core.sh:14](lib/core.sh#L14) · alan adı: [lib/core.sh:43](lib/core.sh#L43) · `grep -oE`: [lib/core.sh:85](lib/core.sh#L85) · `grep -E` + `sed -E` ayar satırları: [lib/common.sh:149](lib/common.sh#L149)-[150](lib/common.sh#L150) · ping istatistiklerini ayıklayan `awk` (`match`, `printf`): [lib/core.sh:221](lib/core.sh#L221) · rapor özetini ayıklayan `awk`: [lib/rapor.sh:56](lib/rapor.sh#L56) · `dig` çıktısından DNS sunucusu ve süreyi ayıklayan `awk`: [lib/core.sh:194](lib/core.sh#L194), yalnızca IP satırını seçen `grep -E`: [lib/core.sh:172](lib/core.sh#L172) |
| 9 | Ayar dosyası / ortam değişkeni | `ayarlari_yukle`: [lib/common.sh:137](lib/common.sh#L137) (`AGTANI_AYAR` [138](lib/common.sh#L138), `AGTANI_<AYAR>` [159](lib/common.sh#L159)) · doğrulama `ayar_ata`: [lib/common.sh:95](lib/common.sh#L95) (`BILDIRIM` regex [111](lib/common.sh#L111)) · [agtani.conf](agtani.conf) |
| 10 | Hata kontrolü (çıkış kodu, bağımlılık, yetki, hatalı girdi) | Çıkış kodları: [lib/common.sh:12](lib/common.sh#L12)-[14](lib/common.sh#L14) · `hata_ver`: [lib/common.sh:52](lib/common.sh#L52) · bağımlılık: [lib/common.sh:196](lib/common.sh#L196) · yetki: [lib/common.sh:214](lib/common.sh#L214), [lib/core.sh:385](lib/core.sh#L385) · girdi doğrulama: [lib/core.sh:401](lib/core.sh#L401), [lib/core.sh:409](lib/core.sh#L409) · `pipefail`: [agtani.sh:8](agtani.sh#L8) |

**Ek özellik:** İnternet sorunu tanılama sihirbazı. `--sihirbaz` [agtani.sh:181](agtani.sh#L181) ·
adımları çalıştıran döngü [lib/sihirbaz.sh:131](lib/sihirbaz.sh#L131) · ping'i engelleyen ağlar için
TCP 443 denemesi [lib/sihirbaz.sh:78](lib/sihirbaz.sh#L78) · adım fonksiyonu adı değişkenden çağrılır
[lib/sihirbaz.sh:141](lib/sihirbaz.sh#L141).

**Ek özellik:** Rapor karşılaştırma ve masaüstü bildirimi. İki özeti eşleştiren `awk` (iki dosya,
`NR == FNR`): [lib/rapor.sh:70](lib/rapor.sh#L70) · bir önceki raporu bulma: [lib/rapor.sh:83](lib/rapor.sh#L83) ·
bildirim kararı: [lib/rapor.sh:100](lib/rapor.sh#L100) · `notify-send` / `gdbus` ve cron'da D-Bus adresi:
[lib/common.sh:232](lib/common.sh#L232).

**Ek özellik:** Ping gecikme istatistikleri. En düşük / ortalama / en yüksek gecikme ve paket kaybı:
[lib/core.sh:215](lib/core.sh#L215) · ondalık gecikmeyi eşikle karşılaştırma (Bash ondalık sayı
karşılaştıramadığı için `awk`): [lib/core.sh:235](lib/core.sh#L235) · yavaş işaretleme:
[lib/core.sh:279](lib/core.sh#L279) · özete yansıması: [lib/rapor.sh:19](lib/rapor.sh#L19).

**Ek özellik:** yad ile grafik arayüz. Ana panel: [ui/yad.sh:646](ui/yad.sh#L646) · sunucu başına özet
ve gecikme çubuğu (`awk`): [ui/yad.sh:241](ui/yad.sh#L241) · ekranların ayrı süreçte açılması:
[ui/yad.sh:683](ui/yad.sh#L683), [agtani.sh:151](agtani.sh#L151).

**Ek özellik:** İzin dışı port uyarısı. İzinli port listesinin doğrulanması:
[lib/common.sh:73](lib/common.sh#L73) · izinli portların ilişkisel diziye konması:
[lib/core.sh:504](lib/core.sh#L504) · yerel adres ve geçici UDP aralığı ayrımı:
[lib/core.sh:474](lib/core.sh#L474), [515](lib/core.sh#L515).

**Ek özellik:** Web ve SSL sertifikası kontrolü. Web adresini parçalara ayıran düzenli ifade:
[lib/web.sh:22](lib/web.sh#L22) · HTTP isteği (`curl -w`): [lib/web.sh:54](lib/web.sh#L54) ·
durum koduna göre `case`: [lib/web.sh:148](lib/web.sh#L148) · sertifikayı alma ve doğrulama
(`openssl s_client`, doğrulama kodunu ayıklayan `sed`): [lib/web.sh:82](lib/web.sh#L82),
[99](lib/web.sh#L99) · bitiş tarihinden kalan gün (`date -d`): [lib/web.sh:105](lib/web.sh#L105) ·
web kontrolü: [lib/web.sh:130](lib/web.sh#L130), listede web adresi: [lib/core.sh:333](lib/core.sh#L333) ·
`/etc/hosts`'taki adlar: [lib/core.sh:180](lib/core.sh#L180) · UYARI'nın rapor özetine yansıması:
[lib/rapor.sh:27](lib/rapor.sh#L27).

**Ek özellik:** Erişim geçmişi. `--gecmis`: [agtani.sh:189](agtani.sh#L189) · rapordan sonra geçmişe
ekleme: [lib/rapor.sh:177](lib/rapor.sh#L177) · sunucu durumunu öncelik dizisiyle (ilişkisel dizi) belirleyen
`awk`: [lib/gecmis.sh:18](lib/gecmis.sh#L18), [22](lib/gecmis.sh#L22) · eski ölçümleri silme:
[lib/gecmis.sh:40](lib/gecmis.sh#L40), [59](lib/gecmis.sh#L59) · erişilebilirlik ve kesinti hesabı (art arda
başarısız ölçümler): [lib/gecmis.sh:84](lib/gecmis.sh#L84), [95](lib/gecmis.sh#L95) · tablo:
[lib/gecmis.sh:144](lib/gecmis.sh#L144).

## Test

- **ShellCheck 0.10.0:** `shellcheck -x agtani.sh lib/*.sh ui/*.sh` uyarı vermez. Dosyalar tek tek
  kontrol edildiğinde çıkan yanlış uyarılar, gerekçeleri yorumda yazılarak kapatılmıştır.
- **Uçtan uca:** bütün CLI parametreleri beklenen çıkış koduyla; cron ekle / durum / kaldır;
  cron benzeri boş ortamda (`env -i`, başka dizinden) rapor üretimi; `tr_TR.UTF-8` ve `C` locale'de
  aynı sonuç; TUI ve GUI'nin bütün ekranları, hatalı girdiler ve İptal.
- **Sihirbaz:** ağ fonksiyonları sahteleriyle değiştirilerek 9 senaryo denendi (IP yok, ağ geçidi yok,
  modem kapalı, modem ping'i engelliyor, internet servis sağlayıcısı kopuk, dış ağda ping engelli,
  DNS tanımsız, DNS yanıtsız, HTTPS engelli); her biri doğru adımda durup doğru öneriyi veriyor.
- **Gecikme istatistikleri:** düşük eşikle yavaş işaretleme, yalnızca yavaş sunucu varken çıkış
  kodunun 0 kalması, sahte ping çıktısıyla paket kaybı ayrıştırma ve Türkçe locale'de ondalık
  ayırıcı (awk `C` locale'inde çalıştığı için `38.2` virgüle dönmüyor) denendi.
- **dig:** `host` çalışmadığında adın `dig` ile çözüldüğü (sahte bir `host` ile), `dig` kurulu değilken
  DNS satırının ek bilgisiz kaldığı ve Türkçe locale'de aynı sonucun alındığı denendi.
- **Web ve SSL kontrolü:** yerelde `openssl s_server` ile açılan kendinden imzalı ve süresi dolmuş
  sertifikalı sunucular, `python3 -m http.server` ile 200 ve 404 yanıtları, kapalı port (bağlantı
  reddedildi), olmayan alan adı (web kontrolleri atlanıyor), http → https yönlendirmesi, başka bir ada
  verilmiş sertifika (`wrong.host.badssl.com`), hatalı web adresleri ve port (satır uyarılıp atlanıyor);
  düşük `SERTIFIKA_GUN` ve `HTTP_ESIK` ile UYARI durumu, raporda `BAŞARILI → UYARI` değişikliği denendi.
- **Ping engeli:** ping'e yanıt vermeyen ama 80/443 portları açık `pardus.org.tr` uyarı olarak, ping ve
  portu birlikte yanıtsız bir adres (`10.255.255.1`) başarısız olarak işaretleniyor; yalnızca ping engelli
  sunucular varken çıkış kodu 0, raporda `UYARI (ping engelli)`, geçmişte %100 erişilebilir.
- **Erişim geçmişi:** iki günlük, 30 dakika aralıklı yapay bir geçmişle (bir sunucuda iki kesinti, birinde
  hâlâ süren kesinti, 40 gün önceki eski bir ölçüm) yüzde, ortalama gecikme ve kesinti süreleri elle
  hesaplananla karşılaştırıldı; 1 / 7 / 60 günlük süre seçimi, eski ölçümün raporla silinmesi, boş geçmiş,
  hatalı gün sayısı (`abc` → çıkış kodu 2), Türkçe ve `C` locale denendi. TUI ekranı bir sahte terminalde
  tuşlarla gezilerek, yad ekranı sahte ve gerçek yad ile denendi.
- **yad arayüzü:** her çağrıyı kaydeden sahte bir `yad` ile ana panel ve yedi ekranın akışı denendi
  (hatalı adres / port, olmayan liste, İptal, ayrıntı tablosu, cron ekle / kaldır); gerçek yad'da
  bütün pencerelerin seçenekleri hatasız kabul ediliyor. `AGTANI_GUI=zenity` ile Zenity yedeği de denendi.
- **Port uyarısı:** sahte `ss` çıktısıyla dışarıya açık izinsiz TCP portları (`3306`, `8080`, geçici
  aralıkta dinleyen bir TCP sunucusu) uyarılıyor ve çıkış kodu 1 oluyor; yerel ve geçici UDP portları
  uyarı vermiyor; hatalı ve boş `IZINLI_PORTLAR` denendi; GUI port ekranında da görünüyor.
- **Rapor karşılaştırma:** ilk rapor, değişiklik olmayan rapor ve durumu değişen, eklenen, çıkarılan
  sunucuların hepsi doğru bulunuyor; bildirim cron benzeri boş ortamda (`env -i`) da gönderiliyor.
