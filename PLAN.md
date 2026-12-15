# Proje Planı — Pardus Ağ Tanılama Aracı

BLM0365 Linux Araçları ve Kabuk Programlama, 2026-2027 Güz dönemi projesi.
Seçilen modül: **3.6 Ağ Tanılama Aracı**.

Bu dosya geliştirme planıdır. Fazlar tamamlandıkça işaretlenir, yeni fikirler en alttaki
"Sonra eklenecekler" bölümüne yazılır.

## Hedef

Pardus üzerinde çalışan, Bash ile yazılmış bir ağ tanılama aracı. Asıl işi yapan fonksiyonlar
tek bir yerde (`lib/`) durur; GUI (Zenity), TUI (whiptail) ve CLI kipleri bu fonksiyonları çağırır.
Aynı işi yapan kod üç kez yazılmaz.

## Klasör yapısı

```
pardus-ag-tanilama/
├─ agtani.sh          # giriş noktası, parametreleri ayrıştırır, kipi seçer
├─ agtani.conf        # ayarlar (ortam değişkenleri AGTANI_<AYAR> ile ezilebilir)
├─ sunucular.txt      # kontrol edilecek sunucu listesi (Faz 2)
├─ lib/
│  ├─ common.sh       # log, hata, ayar okuma, bağımlılık ve yetki kontrolü
│  ├─ core.sh         # ağ işlevleri (Faz 2)
│  ├─ web.sh          # web adresi ve SSL sertifikası kontrolleri (ek özellik)
│  ├─ rapor.sh        # tarihli rapor, sunucu özeti, önceki raporla karşılaştırma (Faz 3)
│  ├─ gecmis.sh       # erişim geçmişi: CSV'ye ekleme, erişilebilirlik ve kesinti hesabı
│  ├─ arayuz.sh       # TUI ve GUI'nin ortak yardımcıları (Faz 5)
│  ├─ cron.sh         # cron'a ekleme / kaldırma / durum (Faz 3)
│  └─ sihirbaz.sh     # internet sorunu tanılama sihirbazı (ek özellik)
├─ ui/
│  ├─ tui.sh          # whiptail ekranları (Faz 4)
│  ├─ yad.sh          # yad ana paneli ve ekranları (ek özellik)
│  └─ gui.sh          # Zenity ekranları (Faz 5)
├─ logs/              # çalışma günlüğü (repoya girmez)
├─ raporlar/          # üretilen raporlar (repoya girmez)
└─ docs/              # ekran görüntüleri
```

## Asgari modül işlevleri (doküman 3.6)

- [x] IP adresi, ağ geçidi ve DNS bilgilerini gösterme
- [x] Sunucu listesi için erişilebilirlik (`ping`), isim çözümleme (`host`, `dig`) ve port (`nc`) kontrolü: `host`, çözemezse `dig`; `dig` ile DNS sunucusu ve sorgu süresi
- [x] Dinlenen portları ve bunları kullanan programları listeleme (`ss`)
- [x] Rapor: kontrol sonuçlarının başarılı / başarısız olarak özetlenmesi

## Zorunlu özellikler (doküman bölüm 4)

| No | Özellik | Nerede karşılanacak | Durum |
| --- | --- | --- | --- |
| 1 | Üç çalışma kipi (GUI, TUI, CLI), parametreyle seçim | `agtani.sh` (case), `ui/tui.sh`, `ui/gui.sh`, ortak: `lib/arayuz.sh` | [x] |
| 2 | Cron ile zamanlama (ekle / kaldır) | `lib/cron.sh` (`--cron-ekle`, `--cron-kaldir`, `--cron-durum`) | [x] |
| 3 | Tarihli log (`>>` ve `2>>`) | `lib/common.sh` → `log_yaz`, `lib/core.sh` (komut hataları `2>>`) | [x] |
| 4 | En az 3 fonksiyon | bütün dosyalar | [x] |
| 5 | `if`, `case`, döngü | `agtani.sh`, `lib/common.sh` | [x] |
| 6 | Bash dizisi | `lib/common.sh` (ayar anahtarları, bağımlılıklar), `lib/core.sh` (sunucu satırındaki `portlar` dizisi) | [x] |
| 7 | En az 3 komutluk pipe zinciri | `lib/core.sh` → `dns_sunuculari` (`resolvectl \| grep \| sort`), `dinlenen_portlar` (`ss \| awk \| sed \| sort`) | [x] |
| 8 | Düzenli ifade (grep / sed / awk) | `lib/common.sh` (ayar satırları, sayı doğrulama), `lib/core.sh` | [x] |
| 9 | Ayar dosyası / ortam değişkeni | `agtani.conf`, `ayarlari_yukle` | [x] |
| 10 | Hata kontrolü (çıkış kodu, bağımlılık, yetki, hatalı girdi) | `lib/common.sh` (bağımlılık, yetki, ayar), `lib/core.sh` (komut çıkış kodları, girdi doğrulama) | [x] |

README'deki son tabloda dosya **ve satır numarası** istenir; satırlar kod değiştikçe kaydığı için
o tablo en son (Faz 6) doldurulur. Kod değişirse README'deki satır numaraları da güncellenmeli.

## Fazlar

### Faz 1 — İskelet ve ortak altyapı ✅
- [x] Repo, `.gitattributes` (LF satır sonu), `.gitignore`
- [x] Plan ve README taslağı
- [x] `agtani.sh`: parametreleri `case` ile ayrıştırma, yardım ve sürüm
- [x] `log_yaz`: tarihli günlük, `hata_ver`: anlaşılır hata ve çıkış kodu
- [x] `agtani.conf` okuma, `AGTANI_*` ortam değişkenleriyle ezme, değer doğrulama
- [x] Bağımlılık kontrolü (eksik komut için Pardus paket adı), root yetkisi kontrolü

### Faz 2 — Çekirdek ağ işlevleri (`lib/core.sh`) ✅
- [x] Ağ bilgileri: IP adresleri, ağ geçidi, DNS sunucuları
- [x] Tek sunucu kontrolü: ping, isim çözümleme, port
- [x] Sunucu listesi dosyasını okuyup her satırı kontrol etme (`while read`)
- [x] Dinlenen portlar ve programlar (`ss -tulnp | awk | sed | sort`), root değilse uyarı
- [x] Komut hatalarını `2>>` ile log dosyasına yazma
- [x] Girdi doğrulama: IP, alan adı, port numarası (regex)

### Faz 3 — CLI kipi, rapor ve cron ✅
- [x] `--bilgi`, `--kontrol [dosya]`, `--portlar` CLI çıktıları
- [x] `--rapor`: başarılı / başarısız özet tablo, tarihli dosya adıyla `raporlar/` altına
- [x] `--cron-ekle <dakika>` ve `--cron-kaldir` ve `--cron-durum` (aynı satır iki kez eklenmez, kullanıcının diğer görevleri korunur)
- [x] Cron ortamında çalışma (mutlak yollar, PATH)

### Faz 4 — TUI (whiptail) ✅
- [x] Ana menü (`--tui`; terminal yoksa ya da 80x20'den küçükse anlaşılır hata)
- [x] Ağ bilgileri, sunucu kontrolü (liste, başka dosya, tek sunucu), port listesi ekranları
- [x] Rapor ve cron ayar ekranları (kaldırmadan önce onay, menüde güncel cron durumu)
- [x] Hataların whiptail kutusunda gösterilmesi (lib/ fonksiyonları alt kabukta çalışır; `hata_ver` arayüzü kapatmaz)

### Faz 5 — GUI (Zenity) ✅
- [x] Ana menü (`--gui`; masaüstü oturumu yoksa anlaşılır hata)
- [x] Ekranlar (TUI ile aynı core fonksiyonlarını kullanır; ortak yardımcılar `lib/arayuz.sh`'de)
- [x] Uzun işlemlerde ilerleme penceresi (liste kontrolünde yüzde, rapor ve tek sunucuda hareketli çubuk; İptal süreç ağacını durdurur)
- [x] Hataların Zenity hata penceresinde gösterilmesi

### Faz 6 — Test ve dokümantasyon
- [x] Pardus sanal makinede bütün kiplerin uçtan uca testi (CLI çıkış kodları, cron, `env -i` ortamı, tr/C locale, TUI ve GUI ekranları)
- [x] ShellCheck uyarılarının giderilmesi (0.10.0; yanlış uyarılar gerekçeli yorumla kapatıldı)
- [x] README: tanıtım, kurulum, bağımlılıklar, zorunlu özellikler tablosu (satır numaralı)
- [ ] Ekran görüntüleri `docs/` altına (dosya adları `docs/README.md`'de)
- [ ] En az 3 dakikalık sesli YouTube videosu, bağlantısı README'ye

## Commit kuralları

- Her anlamlı adımdan sonra commit atılır; commit'ler günlere yayılır.
- Mesaj o adımda ne yapıldığını anlatır. Örnek: `Sunucu listesindeki her satır için ping kontrolü eklendi`.
- "update", "düzeltme", "son hali" gibi mesajlar kullanılmaz.

## Sonra eklenecekler

Zorunlu maddeler bittikten sonra değerlendirilecek fikirler:

- [x] İnternet sorunu tanılama sihirbazı (arayüz → ağ geçidi → dış IP → DNS adım adım): `--sihirbaz`, `lib/sihirbaz.sh`, TUI ve GUI menüsünde
- [x] Son raporu bir öncekiyle karşılaştırıp değişen sunucuları bildirme: rapora "Önceki Rapora Göre Değişiklikler" bölümü (`lib/rapor.sh`)
- [x] Ping gecikmesi istatistikleri (ortalama / en düşük / en yüksek), eşik aşılınca "yavaş": `YAVAS_ESIK` ayarı, `[ !! ]` etiketi, özet ve raporda YAVAŞ
- [x] yad ile grafik arayüz: simgeli ana panel, durum özeti, renkli tablolar, gecikme çubuğu; yad yoksa Zenity (`AGTANI_GUI`)
- [x] İzin verilen port listesi dışında dinlenen port için uyarı: `IZINLI_PORTLAR` ayarı, `[ !! ]` / `[yerel]` / `[geçici]` etiketleri
- [x] Cron'da sunucu düşerse `notify-send` ile bildirim: `notify-send` yoksa `gdbus`; `BILDIRIM` ayarı
- [x] Web ve SSL sertifikası kontrolü: listede `https://...` adresi; HTTP durum kodu ve yanıt süresi (`curl`), sertifikanın geçerliliği ve kalan gün (`openssl`); `HTTP_ESIK`, `SERTIFIKA_GUN` ayarları, UYARI durumu
- [x] Erişim geçmişi: her raporun sonucu `raporlar/gecmis.csv`'ye ekleniyor; `--gecmis [gün]` ile sunucu başına erişilebilirlik yüzdesi, kesinti sayısı ve son kesinti; `GECMIS_GUN` ile eski ölçümler siliniyor; üç arayüzde ekran
