# Pardus Ağ Tanılama Aracı

Pardus için Bash ile yazılmış bir ağ tanılama aracı. "İnternet çalışmıyor" sorununu adım adım
daraltıp nedenini söyleyen bir sihirbazı vardır. Bunun yanında makinenin ağ bilgilerini gösterir, bir sunucu
listesinin erişilebilirliğini (ping), isim çözümlemesini (DNS) ve portlarını kontrol eder, makinede
dinlenen portları ve bunları kullanan programları listeler, sonuçları tarihli rapor dosyalarına yazar
ve rapor üretimini cron ile zamanlar.

Araç üç kipte çalışır: **grafik arayüz** (Zenity), **terminal arayüzü** (whiptail) ve arayüzsüz
**komut satırı**. Üç kip de aynı fonksiyonları (`lib/`) kullanır; ağ işlerini yapan kod bir kez yazılmıştır.

> BLM0365 Linux Araçları ve Kabuk Programlama dersi, 2026-2027 Güz dönemi projesi.
> Seçilen modül: **3.6 Ağ Tanılama Aracı**. Geliştirme süreci: [PLAN.md](PLAN.md)

**Tanıtım videosu:** _(bağlantı eklenecek)_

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
- **Ağ bilgileri:** arayüzler ve IPv4 adresleri, varsayılan ağ geçidi, DNS sunucuları
  (systemd-resolved kullanılıyorsa gerçek sunucular `resolvectl`'den okunur).
- **Sunucu kontrolü:** listedeki her sunucu için isim çözümleme (`host`), ping ile ortalama gecikme ve
  TCP port kontrolü (`nc`). İsim çözülemezse ping ve port denenmez, "atlandı" olarak işaretlenir.
- **Dinlenen portlar:** `ss` ile TCP/UDP portları ve programlar. Root olmadan başka kullanıcıların
  programları görünmediği için uyarı verilir.
- **Rapor:** ağ bilgileri, sunucu bazında başarılı / başarısız özeti ve ayrıntılı sonuçlar
  `raporlar/rapor-YYYYMMDD-HHMMSS.txt` dosyasına yazılır.
- **Rapor karşılaştırma ve bildirim:** her rapor bir öncekiyle karşılaştırılır; durumu değişen
  (ör. `pardus: BAŞARILI → BAŞARISIZ (PING)`), listeye eklenen ve listeden çıkarılan sunucular rapora
  yazılır. Değişiklik varsa masaüstü bildirimi gösterilir; cron ile üretilen raporlarda da çalışır.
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
| `host` | `bind9-dnsutils` | isim çözümleme |
| `nc` | `netcat-openbsd` | port kontrolü |
| `crontab` | `cron` | zamanlama |
| `whiptail` | `whiptail` | terminal arayüzü (`--tui`) |
| `zenity` | `zenity` | grafik arayüz (`--gui`) |

Masaüstü bildirimi için `notify-send` (`libnotify-bin`) varsa o, yoksa GNOME ile gelen `gdbus`
kullanılır; ikisi de yoksa bildirim gönderilmez, yalnızca loga yazılır.

Pardus'ta çoğu kurulu gelir. Eksikleri tek komutla kurmak için:

```bash
sudo apt install iproute2 iputils-ping bind9-dnsutils netcat-openbsd cron whiptail zenity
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
  --gui                 Grafik arayüzü (Zenity) açar
  --tui                 Terminal arayüzünü (whiptail) açar

Komut satırı işlemleri:
  --bilgi               IP adresi, ağ geçidi ve DNS bilgilerini gösterir
  --kontrol [dosya]     Sunucu listesini kontrol eder (ping, DNS, port)
  --portlar             Dinlenen portları ve programları listeler
  --sihirbaz            İnternet sorununu adım adım tanılar (IP, ağ geçidi, dış ağ, DNS, web)
  --rapor [dosya]       Kontrol sonuçlarını rapor dosyasına yazar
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
```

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

`--kontrol` çıktısı (kısaltılmış):

```
DURUM   SUNUCU         ADRES                  KONTROL    AYRINTI
[ -- ]  google-dns     8.8.8.8                DNS        IP adresi verilmiş
[ OK ]  google-dns     8.8.8.8                PING       ortalama 22.652 ms
[ OK ]  google-dns     8.8.8.8                PORT 53    açık
[ OK ]  pardus         pardus.org.tr          DNS        193.140.63.90
[HATA]  pardus         pardus.org.tr          PING       yanıt yok
[ OK ]  pardus         pardus.org.tr          PORT 443   açık
[HATA]  olmayan-alan   olmayan.invalid        DNS        isim çözülemedi
[ -- ]  olmayan-alan   olmayan.invalid        PING       isim çözülemedi

Özet: 9 başarılı, 3 başarısız, 4 atlandı
```

Raporun sunucu özeti ve önceki rapora göre değişiklikler bölümü:

```
== Sunucu Özeti ==
  google-dns     8.8.8.8                BAŞARILI
  cloudflare     1.1.1.1                BAŞARILI
  pardus         pardus.org.tr          BAŞARISIZ (PING)
  yerel-ssh      127.0.0.1              BAŞARISIZ (PORT 22)
  olmayan-alan   olmayan.invalid        BAŞARISIZ (DNS)

  5 sunucudan 2 tanesi erişilebilir, 3 tanesinde sorun var.

== Önceki Rapora Göre Değişiklikler ==
  Önceki rapor: rapor-20261211-103329.txt
  - pardus: BAŞARILI → BAŞARISIZ (PING)
  - yerel-ssh: BAŞARISIZ (PORT 22) → BAŞARILI
  - olmayan-alan: listeye eklendi (BAŞARISIZ (DNS))
```

## Ekran görüntüleri

**Grafik arayüz (Zenity)**

| Ana menü | Sunucu kontrolü (ilerleme) | Sonuç |
| --- | --- | --- |
| ![GUI ana menü](docs/gui-ana-menu.png) | ![GUI ilerleme](docs/gui-ilerleme.png) | ![GUI sonuç](docs/gui-sonuc.png) |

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
| `RAPOR_DIZINI` | `raporlar` | raporların yazılacağı dizin |
| `LOG_DOSYASI` | `logs/agtani.log` | günlük dosyası |
| `BILDIRIM` | `evet` | rapor bir öncekine göre değişince masaüstü bildirimi (`evet` / `hayır`) |

Göreli yollar proje dizinine göre çözülür (cron başka dizinden çalıştırdığında da doğru yer bulunur).
Sayı olması gereken bir ayara ya da `BILDIRIM`'e hatalı değer yazılırsa uyarı verilip varsayılan kullanılır.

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
```

- `#` ile başlayan satırlar ve boş satırlar atlanır.
- Adres IPv4 ya da alan adı olabilir; port yazılmazsa yalnızca DNS ve ping kontrol edilir.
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
- Cron kısa bir `PATH` ile çalıştığı için betik mutlak yolla çağrılır ve `sbin` dizinleri `PATH`'e eklenir.

## Çıkış kodları ve günlük

| Kod | Anlamı |
| --- | --- |
| 0 | başarılı |
| 1 | en az bir sunucu kontrolü başarısız ya da sihirbaz sorun buldu (cron ve betikler bunu kullanabilir) |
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
│  ├─ rapor.sh        # tarihli rapor, sunucu özeti, önceki raporla karşılaştırma
│  ├─ cron.sh         # cron'a ekleme / kaldırma / durum
│  ├─ sihirbaz.sh     # internet sorunu tanılama sihirbazı
│  └─ arayuz.sh       # TUI ve GUI'nin ortak yardımcıları
├─ ui/
│  ├─ tui.sh          # whiptail ekranları
│  └─ gui.sh          # Zenity ekranları
├─ docs/              # ekran görüntüleri
├─ logs/              # çalışma günlüğü (repoya girmez)
└─ raporlar/          # üretilen raporlar (repoya girmez)
```

Arayüzler ağ işlerini kendileri yapmaz. `lib/arayuz.sh`'deki `arayuz_calistir`, `lib/` fonksiyonlarını
alt kabukta çalıştırıp çıktıyı ve hataları ayrı dosyalara alır; böylece bir hata (`hata_ver` → `exit`)
arayüzü kapatmaz, mesaj whiptail / Zenity hata penceresinde gösterilir.

## Zorunlu özellikler tablosu

Satır numaraları bu sürümdeki kodu gösterir; bağlantılar ilgili satırı açar.

| No | Özellik | Dosya ve satır |
| --- | --- | --- |
| 1 | Üç çalışma kipi, parametreyle seçim | Kip seçimi `case`: [agtani.sh:114](agtani.sh#L114) (`--gui` [115](agtani.sh#L115), `--tui` [124](agtani.sh#L124), CLI [133](agtani.sh#L133)'ten itibaren) · GUI: [ui/gui.sh:363](ui/gui.sh#L363) · TUI: [ui/tui.sh:272](ui/tui.sh#L272) |
| 2 | Cron ile zamanlama | Ekle: [lib/cron.sh:36](lib/cron.sh#L36) (cron satırı [46](lib/cron.sh#L46)) · Kaldır: [lib/cron.sh:59](lib/cron.sh#L59) · Durum: [lib/cron.sh:77](lib/cron.sh#L77) |
| 3 | Tarihli log (`>>`, `2>>`) | `log_yaz`: [lib/common.sh:31](lib/common.sh#L31), `>>` [41](lib/common.sh#L41) · `2>>` örnekleri: [lib/core.sh:56](lib/core.sh#L56), [lib/core.sh:295](lib/core.sh#L295), [lib/cron.sh:30](lib/cron.sh#L30) |
| 4 | En az 3 fonksiyon | 111 fonksiyon; örn. `ip_gecerli_mi` [lib/core.sh:11](lib/core.sh#L11), `sunucu_kontrol` [lib/core.sh:165](lib/core.sh#L165), `rapor_olustur` [lib/rapor.sh:94](lib/rapor.sh#L94) |
| 5 | `if`, `case`, döngü | `if`/`elif`: [lib/common.sh:116](lib/common.sh#L116)-[126](lib/common.sh#L126) · `case`: [agtani.sh:114](agtani.sh#L114), [lib/core.sh:272](lib/core.sh#L272) · `while read`: [lib/core.sh:229](lib/core.sh#L229) · `for`: [lib/core.sh:196](lib/core.sh#L196), sihirbaz adımları [lib/sihirbaz.sh:134](lib/sihirbaz.sh#L134) |
| 6 | Bash dizisi | [lib/common.sh:25](lib/common.sh#L25) (`AYAR_ANAHTARLARI`), ilişkisel dizi [lib/common.sh:150](lib/common.sh#L150) (`PAKET_ADI`), diziye ekleme [lib/common.sh:173](lib/common.sh#L173), satırdan dizi [lib/core.sh:245](lib/core.sh#L245), sihirbaz adım dizisi [lib/sihirbaz.sh:10](lib/sihirbaz.sh#L10) ve ilişkisel diziler [lib/sihirbaz.sh:12](lib/sihirbaz.sh#L12), [23](lib/sihirbaz.sh#L23) |
| 7 | En az 3 komutluk pipe zinciri | `ss \| awk \| sed \| sort`: [lib/core.sh:295](lib/core.sh#L295)-[303](lib/core.sh#L303) · `resolvectl \| grep \| sort`: [lib/core.sh:74](lib/core.sh#L74)-[76](lib/core.sh#L76) · `printf \| grep \| sort \| tail` (önceki rapor): [lib/rapor.sh:63](lib/rapor.sh#L63) |
| 8 | Düzenli ifade (grep / sed / awk) | IPv4 `=~`: [lib/core.sh:13](lib/core.sh#L13) · alan adı: [lib/core.sh:42](lib/core.sh#L42) · `grep -oE`: [lib/core.sh:75](lib/core.sh#L75) · `grep -E` + `sed -E` ayar satırları: [lib/common.sh:124](lib/common.sh#L124)-[125](lib/common.sh#L125) · `awk` desen: [lib/core.sh:155](lib/core.sh#L155) · rapor özetini ayıklayan `awk`: [lib/rapor.sh:34](lib/rapor.sh#L34) |
| 9 | Ayar dosyası / ortam değişkeni | `ayarlari_yukle`: [lib/common.sh:112](lib/common.sh#L112) (`AGTANI_AYAR` [113](lib/common.sh#L113), `AGTANI_<AYAR>` [134](lib/common.sh#L134)) · doğrulama `ayar_ata`: [lib/common.sh:79](lib/common.sh#L79) (`BILDIRIM` regex [94](lib/common.sh#L94)) · [agtani.conf](agtani.conf) |
| 10 | Hata kontrolü (çıkış kodu, bağımlılık, yetki, hatalı girdi) | Çıkış kodları: [lib/common.sh:12](lib/common.sh#L12)-[14](lib/common.sh#L14) · `hata_ver`: [lib/common.sh:46](lib/common.sh#L46) · bağımlılık: [lib/common.sh:168](lib/common.sh#L168) · yetki: [lib/common.sh:186](lib/common.sh#L186), [lib/core.sh:223](lib/core.sh#L223) · girdi doğrulama: [lib/core.sh:239](lib/core.sh#L239), [lib/core.sh:247](lib/core.sh#L247) · `pipefail`: [agtani.sh:8](agtani.sh#L8) |

**Ek özellik:** İnternet sorunu tanılama sihirbazı. `--sihirbaz` [agtani.sh:145](agtani.sh#L145) ·
adımları çalıştıran döngü [lib/sihirbaz.sh:131](lib/sihirbaz.sh#L131) · ping'i engelleyen ağlar için
TCP 443 denemesi [lib/sihirbaz.sh:78](lib/sihirbaz.sh#L78) · adım fonksiyonu adı değişkenden çağrılır
[lib/sihirbaz.sh:141](lib/sihirbaz.sh#L141).

**Ek özellik:** Rapor karşılaştırma ve masaüstü bildirimi. İki özeti eşleştiren `awk` (iki dosya,
`NR == FNR`): [lib/rapor.sh:48](lib/rapor.sh#L48) · bir önceki raporu bulma: [lib/rapor.sh:61](lib/rapor.sh#L61) ·
bildirim kararı: [lib/rapor.sh:78](lib/rapor.sh#L78) · `notify-send` / `gdbus` ve cron'da D-Bus adresi:
[lib/common.sh:204](lib/common.sh#L204).

## Test

- **ShellCheck 0.10.0:** `shellcheck -x agtani.sh lib/*.sh ui/*.sh` uyarı vermez. Dosyalar tek tek
  kontrol edildiğinde çıkan yanlış uyarılar, gerekçeleri yorumda yazılarak kapatılmıştır.
- **Uçtan uca:** bütün CLI parametreleri beklenen çıkış koduyla; cron ekle / durum / kaldır;
  cron benzeri boş ortamda (`env -i`, başka dizinden) rapor üretimi; `tr_TR.UTF-8` ve `C` locale'de
  aynı sonuç; TUI ve GUI'nin bütün ekranları, hatalı girdiler ve İptal.
- **Sihirbaz:** ağ fonksiyonları sahteleriyle değiştirilerek 9 senaryo denendi (IP yok, ağ geçidi yok,
  modem kapalı, modem ping'i engelliyor, internet servis sağlayıcısı kopuk, dış ağda ping engelli,
  DNS tanımsız, DNS yanıtsız, HTTPS engelli); her biri doğru adımda durup doğru öneriyi veriyor.
- **Rapor karşılaştırma:** ilk rapor, değişiklik olmayan rapor ve durumu değişen, eklenen, çıkarılan
  sunucuların hepsi doğru bulunuyor; bildirim cron benzeri boş ortamda (`env -i`) da gönderiliyor.
