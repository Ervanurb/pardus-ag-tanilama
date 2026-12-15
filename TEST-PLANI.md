# Elle Test Planı

Her adımda komutu çalıştırın, beklenen sonuçla karşılaştırın ve kutuyu işaretleyin.
📸 işaretli adımlar `docs/` klasörüne konacak ekran görüntüleridir (dosya adı yanında yazar).
Sıra, videoda gösterilecek akışa da uygundur.

Bütün komutlar proje klasöründe çalıştırılır:

```bash
cd ~/Belgeler/pardus-ag-tanilama
```

Çıkış kodunu görmek için komuttan hemen sonra `echo $?` yazın.

---

## 1. Hazırlık

- [ ] `git pull` → "Zaten güncel." (GitHub ile aynı, yeni değişiklik yok)
- [ ] `./agtani.sh -v` → `Pardus Ağ Tanılama Aracı 0.1.0`
- [ ] `./agtani.sh --yardim` → kipler, komut satırı işlemleri ve diğer parametreler listelenir
- [ ] `./agtani.sh --ayarlar` → 12 ayar görünür (`YAVAS_ESIK 200`, `BILDIRIM evet`, `IZINLI_PORTLAR 22,53,631,5353`, `HTTP_ESIK 2000`, `SERTIFIKA_GUN 14` dahil)

## 2. CLI — temel işlemler

- [ ] `./agtani.sh --bilgi` → arayüz ve IP adresi, varsayılan ağ geçidi, DNS sunucuları
- [ ] 📸 `./agtani.sh --kontrol` (**cli-kontrol.png**)
  - `google-dns` ve `cloudflare`: `[ OK ]`, ping satırında `min/ort/maks ... ms`
  - `pardus`: ping `[ !! ] yanıt yok, ping engelli olabilir` (sunucu ping'e yanıt vermiyor ama 80 ve 443 `[ OK ]`)
  - `yerel-ssh`: port 22 `[HATA]` (SSH sunucusu kurulu değilse)
  - `olmayan-alan`: DNS `[HATA] isim çözülemedi`, ping `[ -- ]` atlandı
  - Son satırda `Özet: ...`, `echo $?` → `1` (en az bir kontrol başarısız)
- [ ] `./agtani.sh --portlar` → tablo ve root olmadığı için uyarı; `echo $?` → `0`
- [ ] `sudo ./agtani.sh --portlar` → PROGRAM sütununda program adları (`cupsd`, `avahi-daemon` …)
- [ ] `./agtani.sh --sihirbaz` → 7 adımın hepsi `[ OK ]`, sonda "İnternet bağlantısı çalışıyor."

## 3. Ek özellikler

### Yavaş sunucu
- [ ] `AGTANI_YAVAS_ESIK=5 ./agtani.sh --kontrol` → birkaç ping satırı `[ !! ] yavaş, ... (eşik 5)`,
  özet `... yavaş ...`; çıkış kodu yavaşlıktan dolayı değişmez

### İzin dışı port
- [ ] İkinci bir terminalde: `python3 -m http.server 8080`
- [ ] `./agtani.sh --portlar` → `[ !! ] tcp 8080 ... python3` ve
  `UYARI: 1 beklenmeyen port dışarıya açık: 8080/tcp`; `echo $?` → `1`
- [ ] İkinci terminalde `Ctrl+C`, tekrar `./agtani.sh --portlar` → "Beklenmeyen port yok."

### İnternet sorunu sihirbazı (bağlantı yokken)
- [ ] `nmcli networking off` (ya da sağ üstten ağı kapatın)
- [ ] `./agtani.sh --sihirbaz` → ilk adımlardan biri `[HATA]`, sonrakiler `[ -- ]`,
  sonda `Teşhis: ...` önerisi; `echo $?` → `1`
- [ ] `nmcli networking on` ile bağlantıyı geri açın, birkaç saniye bekleyip sihirbazı tekrar çalıştırın → hepsi `[ OK ]`

### Web ve SSL sertifikası kontrolü

- [ ] `./agtani.sh --kontrol | grep github-web` → `HTTPS 200, ... ms` ve `SSL geçerli, N gün kaldı (bitiş ...)`
- [ ] `AGTANI_SERTIFIKA_GUN=400 ./agtani.sh --kontrol | grep github-web` → SSL satırı `[ !! ]` ve "N gün kaldı (..., eşik 400 gün)"; özette "uyarı"
- [ ] Kendinden imzalı yerel sunucu (ikinci terminalde):
  ```bash
  cd /tmp && openssl req -x509 -newkey rsa:2048 -nodes -keyout k.pem -out c.pem -days 5 -subj /CN=localhost && openssl s_server -accept 8443 -cert c.pem -key k.pem -www
  ```
  Bu terminalde: `echo "yerel-https https://localhost:8443/" > /tmp/web.txt && ./agtani.sh --kontrol /tmp/web.txt` → DNS `127.0.0.1 (/etc/hosts)`, SSL `[HATA] kendinden imzalı`. Sonra ikinci terminalde Ctrl+C.
- [ ] `echo "olmayan https://pardus.org.tr/yok-sayfa" > /tmp/web.txt && ./agtani.sh --kontrol /tmp/web.txt` → HTTPS `[HATA] /yok-sayfa: 404 sayfa bulunamadı`

### Erişim geçmişi

- [ ] Birkaç kez `./agtani.sh --rapor` çalıştırın (ya da cron'u 1 dakikaya kurup birkaç dakika bekleyin)
- [ ] `./agtani.sh --gecmis` → "Erişim geçmişi: son 7 gün, N rapor", sunucu başına ERİŞİM yüzdesi; `olmayan-alan` için %0.0 ve "sürüyor"
- [ ] `head -3 raporlar/gecmis.csv` → başlık satırı ve `tarih,zaman_damgasi,sunucu,...` satırları
- [ ] `./agtani.sh --gecmis abc; echo $?` → `HATA: Gün sayısı ...`, çıkış kodu 2

### Rapor, karşılaştırma ve bildirim
- [ ] `./agtani.sh --rapor` → "Rapor oluşturuldu: .../raporlar/rapor-....txt", özet satırı ve
  "Önceki Rapora Göre Değişiklikler" bölümü
- [ ] `AGTANI_YAVAS_ESIK=5 ./agtani.sh --rapor` → değişikliklerde `... BAŞARILI → YAVAŞ`,
  **masaüstünde "Sunucu durumu değişti" bildirimi**
- [ ] `./agtani.sh --rapor` → bu sefer `YAVAŞ → BAŞARILI` değişikliği ve yine bildirim
- [ ] `less "$(ls -t raporlar/* | head -1)"` → ağ bilgileri, sunucu özeti, değişiklikler, ayrıntılı sonuçlar (`q` ile çıkın)

## 4. Cron

- [ ] `./agtani.sh --cron-ekle 1` → görev eklendi mesajı
- [ ] `./agtani.sh --cron-ekle 1` (tekrar) → aynı görev ikinci kez eklenmez
- [ ] `crontab -l` → `*/1 * * * * ".../agtani.sh" --rapor ...` satırı
- [ ] `./agtani.sh --cron-durum` → görev tanımlı; `echo $?` → `0`
- [ ] 1–2 dakika bekleyin → `ls -t raporlar | head -3` en üstte yeni rapor;
  `tail -5 logs/agtani.log` içinde cron'un yazdığı satırlar
- [ ] `./agtani.sh --cron-kaldir` → görev kaldırıldı; `crontab -l` → görev yok
- [ ] `./agtani.sh --cron-durum` → "tanımlı değil"; `echo $?` → `1`

## 5. Hata kontrolü

| Komut | Beklenen | Çıkış kodu |
| --- | --- | --- |
| `./agtani.sh --bilinmeyen` | `HATA: Bilinmeyen parametre` | 2 |
| `./agtani.sh --kontrol /yok.txt` | `HATA: Sunucu listesi bulunamadı` | 2 |
| `./agtani.sh --cron-ekle 0` | `HATA: Dakika 1 ile 59 arasında ...` | 2 |
| `./agtani.sh --cron-ekle abc` | aynı hata | 2 |
| `AGTANI_PING_SAYISI=abc ./agtani.sh --ayarlar` | `UYARI: ... varsayılan kullanılıyor`, `PING_SAYISI 3` | 0 |
| `AGTANI_IZINLI_PORTLAR=70000 ./agtani.sh --portlar` | `UYARI: IZINLI_PORTLAR ...`, kontrol kapalı | 0 |
| `env -u DISPLAY -u WAYLAND_DISPLAY ./agtani.sh --gui` | `HATA: ... masaüstü oturumu bulunamadı` | 2 |

- [ ] Tablodaki her satır denendi
- [ ] `tail -8 logs/agtani.log` → denemeler tarih ve `[HATA]` / `[UYARI]` seviyesiyle loglanmış

## 6. TUI (`./agtani.sh --tui`)

Ok tuşları ve Enter ile gezinin; uzun pencerelerde Tab ile Tamam'a geçin.

- [ ] 📸 Ana menü: 8 madde ve Çıkış görünür (**tui-ana-menu.png**)
- [ ] 1 Ağ bilgileri → IP, ağ geçidi, DNS
- [ ] 2 Sihirbaz → "Lütfen bekleyin" kutusu, ardından 7 adımlık sonuç
- [ ] 📸 3 Sunucu kontrolü → 1 Sunucu listesi → sonuç tablosu (**tui-kontrol.png**)
- [ ] 3 → 2 Başka liste → olmayan bir yol yazın (ör. `/yok.txt`) → hata kutusu
- [ ] 📸 3 → 3 Tek sunucu → adres `pardus.org.tr`, port `70000` → hata kutusu (**tui-hata.png**)
- [ ] 3 → 3 Tek sunucu → adres `999.1.1.1` → geçersiz adres hatası
- [ ] 3 → 3 Tek sunucu → adres `pardus.org.tr`, port `443` → sonuç tablosu
- [ ] 4 Dinlenen portlar → root uyarısı ve tablo
- [ ] 5 Rapor oluştur → rapor içeriği pencerede
- [ ] 6 Erişim geçmişi → süre menüsü (24 saat / 7 gün / 30 gün) → 7 gün → sunucu başına erişim yüzdesi tablosu
- [ ] 7 Zamanlama → menünün üstünde cron durumu → 1 Ekle → `abc` yazın → hata; tekrar 1 → `30` → eklendi
- [ ] 7 Zamanlama → 2 Kaldır → onay sorusu → Evet → kaldırıldı
- [ ] 3 → 3 Tek sunucu → adres `https://github.com/`, port boş → HTTPS ve SSL satırları
- [ ] 8 Ayarlar → 12 ayar ve ayar dosyasının yolu
- [ ] 0 Çıkış → terminale dönülür
- [ ] Terminal penceresini çok küçültüp `./agtani.sh --tui` → 80x20'den küçük olduğu için hata

## 7. GUI (`./agtani.sh --gui`)

yad kurulu olduğu için yeni arayüz açılır. Panel açık kalır; her simge kendi penceresini açar.

- [ ] 📸 Ana panel: üstte IP, ağ geçidi, "İnternet: ✔ bağlı", "Otomatik rapor: kapalı"; altında
  8 simge (**gui-ana-menu.png**)
- [ ] Fareyi bir simgenin üzerinde bekletin → açıklama (ipucu) görünür
- [ ] Pencereyi kenarından çekerek ya da büyüt düğmesiyle büyütün → simgeler yeni genişliğe göre yeniden dizilir
- [ ] Bir simgeye **tek tıklayın** → ilgili pencere açılır, panel açık kalır
- [ ] Ağ bilgileri → arayüz, ağ geçidi ve DNS satırları tablo halinde
- [ ] İnternet sorunu sihirbazı → "Adım n/7" yazan ilerleme çubuğu, sonra yeşil başlık ve 7 yeşil satır
- [ ] Sihirbaz sonucunda **Tekrar dene** → sihirbaz baştan çalışır
- [ ] Sihirbaz çubuğu ilerlerken **İptal** → pencere kapanır
- [ ] Sunucu kontrolü → formda "Liste dosyasındaki sunucular" seçili → **Kontrol et**
- [ ] 📸 Yüzdeli ilerleme çubuğu "Kontrol ediliyor: ad (n/5)" (**gui-ilerleme.png**)
- [ ] 📸 Sonuç: kırmızı başlık "5 sunucudan 3 tanesinde sorun var", renkli satırlar, gecikme
  çubukları, "Sorunlu kontroller" sütunu (**gui-sonuc.png**)
- [ ] Sonuçta **Ayrıntılar** → her kontrol ayrı satırda; **Özete dön**
- [ ] Sütun başlığına tıklayın → tablo o sütuna göre sıralanır
- [ ] Sunucu kontrolü → "Tek sunucu", adres `999.1.1.1` → hata penceresi
- [ ] Sunucu kontrolü → "Tek sunucu", adres `pardus.org.tr`, port `70000` → hata penceresi
- [ ] Sunucu kontrolü → "Tek sunucu", adres `1.1.1.1`, port `53,443` → "✔ Sunucuya erişilebiliyor."
- [ ] Sunucu kontrolü → Liste dosyası düğmesiyle başka bir dosya seçin → o dosya kontrol edilir
- [ ] Sunucu kontrolü sırasında **İptal** → ardından terminalde `pgrep -a ping` boş olmalı
- [ ] Dinlenen portlar → yeşil "Beklenmeyen port yok", gri yerel / geçici satırlar
- [ ] İkinci terminalde `python3 -m http.server 8080` → Dinlenen portlar → kırmızı başlık ve kırmızı
  8080 satırı; sonra sunucuyu `Ctrl+C` ile kapatın
- [ ] Rapor oluştur → bekleme çubuğu, rapor penceresi; **Raporlar klasörünü aç** dosya yöneticisini açar
- [ ] Zamanlama → aralığı 1 yapıp **Kaydet** → bilgi penceresi, başlık "her 1 dakikada bir"
- [ ] Ana panelde **Durumu yenile** → "Otomatik rapor: her 1 dakikada bir"
- [ ] Zamanlama → **Görevi kaldır** → onay → Evet → "Otomatik rapor kapalı"
- [ ] Erişim geçmişi → renkli tablo, erişim çubuğu; **24 saat** / **30 gün** düğmeleri süreyi değiştirir
- [ ] Ayarlar → 12 ayar açıklamalarıyla; **Ayar dosyasını aç** metin düzenleyiciyi açar
- [ ] Paneldeki **Kapat** → panel kapanır

**Zenity yedeği:**
- [ ] `AGTANI_GUI=zenity ./agtani.sh --gui` → eski Zenity menüsü açılır; bir işlem deneyip kapatın

## 8. Bitiriş

- [ ] `crontab -l` → test görevi kalmamış
- [ ] `git status` → yalnızca yeni ekran görüntüleri (ve bu dosya) görünür
- [ ] 7 ekran görüntüsü `docs/` altında doğru adlarla
- [ ] Video çekildi ve yüklendi; bağlantı hazır

Bir adım beklenenden farklı sonuç verirse komutu, çıktıyı (ya da ekran görüntüsünü) ve adım
numarasını yazmanız yeterli.
