#!/usr/bin/env bash
#
# Pardus Ağ Tanılama Aracı - giriş noktası
#
# Parametreleri ayrıştırır ve istenen kipi (GUI, TUI, CLI) başlatır.
# Asıl işi yapan fonksiyonlar lib/ altındadır; bu dosya yalnızca yönlendirir.

set -o pipefail

# Cron çok kısa bir PATH ile çalışır (/usr/bin:/bin); ağ araçlarının bulunduğu
# sbin dizinleri de eklenir.
PATH="$PATH:/usr/local/sbin:/usr/sbin:/sbin"

# Regex aralıkları ([a-z], [A-Z]) sistemin diline göre yorumlanır; tr_TR.UTF-8'de 'i' ve 'I'
# bu aralıklara girmez. Sıralama C'ye sabitlenir ki terminalde ve cron'da aynı sonuç çıksın.
# Yalnızca LC_COLLATE değişir: LC_ALL=C Türkçe karakterli çıktının hizasını bozardı.
export LC_COLLATE=C

# Cron'dan çalıştırıldığında da doğru yolları bulmak için betiğin bulunduğu dizin
PROJE_DIZINI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SURUM="0.1.0"

# shellcheck source=lib/common.sh
source "$PROJE_DIZINI/lib/common.sh"
# shellcheck source=lib/core.sh
source "$PROJE_DIZINI/lib/core.sh"
# shellcheck source=lib/web.sh
source "$PROJE_DIZINI/lib/web.sh"
# shellcheck source=lib/rapor.sh
source "$PROJE_DIZINI/lib/rapor.sh"
# shellcheck source=lib/gecmis.sh
source "$PROJE_DIZINI/lib/gecmis.sh"
# shellcheck source=lib/cron.sh
source "$PROJE_DIZINI/lib/cron.sh"
# shellcheck source=lib/sihirbaz.sh
source "$PROJE_DIZINI/lib/sihirbaz.sh"

# Grafik arayüzün hangi araçla açılacağını yazar: "yad" ya da "zenity".
# AGTANI_GUI=yad|zenity ile seçilebilir; boşsa yad kuruluysa yad, değilse Zenity kullanılır.
grafik_arac_sec() {
    case "${AGTANI_GUI:-}" in
        yad|zenity) echo "$AGTANI_GUI" ;;
        "")
            if command -v yad >/dev/null 2>&1; then echo "yad"; else echo "zenity"; fi
            ;;
        *)
            uyari_ver "AGTANI_GUI 'yad' ya da 'zenity' olmalı: '$AGTANI_GUI'. Otomatik seçiliyor."
            if command -v yad >/dev/null 2>&1; then echo "yad"; else echo "zenity"; fi
            ;;
    esac
}

# Kullanım bilgisini ekrana yazar
kullanim_goster() {
    cat <<EOF
Pardus Ağ Tanılama Aracı $SURUM

Kullanım: $(basename "$0") <parametre>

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
EOF
}

# Sunucu listesini kontrol edip sonuç tablosunu basar.
# Çıkış kodu: 0 hepsi başarılı, 1 en az bir kontrol başarısız, 2+ dosya hatası.
kontrol_calistir() {
    local sonuclar kod
    # Kontrol alt kabukta çalışır; dosya hatasında hata_ver orada çıkar,
    # mesaj zaten verildiği için burada yalnızca aynı kodla çıkılır.
    sonuclar="$(sunucu_listesi_kontrol "$1")"
    kod=$?
    if [[ $kod -gt 1 ]]; then
        exit "$kod"
    fi
    kontrol_sonuclarini_goster <<< "$sonuclar"
    return "$kod"
}

# Rapor dosyasını oluşturup yolunu, özet satırını ve önceki rapora göre değişiklikleri
# ekrana yazar; değişiklik varsa masaüstü bildirimi gönderir (cron'da da çalışır).
rapor_calistir() {
    local rapor_dosyasi kod
    rapor_dosyasi="$(rapor_olustur "$1")"
    kod=$?
    if [[ $kod -gt 1 ]]; then
        exit "$kod"
    fi
    echo "Rapor oluşturuldu: $rapor_dosyasi"
    grep -E '^Özet:' "$rapor_dosyasi"
    sed -n '/^== Önceki Rapora Göre Değişiklikler ==/,/^$/p' "$rapor_dosyasi" | sed '/^$/d'
    degisiklik_bildirimi "$rapor_dosyasi"
    return "$kod"
}

# İnternet sihirbazını çalıştırıp sonucu ekrana yazar.
# Çıkış kodu: 0 bağlantı çalışıyor, 1 sorun bulundu.
sihirbaz_calistir() {
    local sonuclar kod
    sonuclar="$(internet_sihirbazi)"
    kod=$?
    sihirbaz_sonucunu_goster <<< "$sonuclar"
    return "$kod"
}

main() {
    if [[ $# -eq 0 ]]; then
        kullanim_goster
        exit "$KOD_HATALI_GIRDI"
    fi

    ayarlari_yukle
    log_yaz "BILGI" "Çalıştırıldı: $*"

    # Ağ işlemi yapan parametreler önce bağımlılıkları kontrol eder;
    # arayüz kipleri ayrıca kendi araçlarını ister.
    case "$1" in
        --gui)
            # Arayüz dosyaları yalnızca bu kipte yüklenir
            # shellcheck source=lib/arayuz.sh
            source "$PROJE_DIZINI/lib/arayuz.sh"
            if [[ "$(grafik_arac_sec)" == "yad" ]]; then
                bagimlilik_kontrol "${TEMEL_KOMUTLAR[@]}" yad crontab
                # shellcheck source=ui/yad.sh
                source "$PROJE_DIZINI/ui/yad.sh"
                yad_baslat
            else
                bagimlilik_kontrol "${TEMEL_KOMUTLAR[@]}" zenity crontab
                # shellcheck source=ui/gui.sh
                source "$PROJE_DIZINI/ui/gui.sh"
                gui_baslat
            fi
            ;;
        --gui-ekran)
            # yad panelindeki düğmelerin açtığı ekranlar (iç kullanım)
            bagimlilik_kontrol "${TEMEL_KOMUTLAR[@]}" yad crontab
            # shellcheck source=lib/arayuz.sh
            source "$PROJE_DIZINI/lib/arayuz.sh"
            # shellcheck source=ui/yad.sh
            source "$PROJE_DIZINI/ui/yad.sh"
            yad_ekran_ac "${2:-}"
            ;;
        --tui)
            bagimlilik_kontrol "${TEMEL_KOMUTLAR[@]}" whiptail crontab
            # Arayüz dosyaları yalnızca bu kipte yüklenir
            # shellcheck source=lib/arayuz.sh
            source "$PROJE_DIZINI/lib/arayuz.sh"
            # shellcheck source=ui/tui.sh
            source "$PROJE_DIZINI/ui/tui.sh"
            tui_baslat
            ;;
        --bilgi)
            bagimlilik_kontrol ip
            ag_bilgisi_goster
            ;;
        --kontrol)
            bagimlilik_kontrol ping host nc
            kontrol_calistir "${2:-}"
            ;;
        --portlar)
            bagimlilik_kontrol ss
            dinlenen_portlari_goster
            ;;
        --sihirbaz)
            bagimlilik_kontrol ip ping host nc
            sihirbaz_calistir
            ;;
        --rapor)
            bagimlilik_kontrol ip ping host nc
            rapor_calistir "${2:-}"
            ;;
        --gecmis)       gecmis_ozeti "${2:-7}" ;;
        --cron-ekle)
            bagimlilik_kontrol crontab
            cron_ekle "${2:-}"
            ;;
        --cron-kaldir)
            bagimlilik_kontrol crontab
            cron_kaldir
            ;;
        --cron-durum)
            bagimlilik_kontrol crontab
            cron_durumu
            ;;
        --ayarlar)      ayarlari_goster ;;
        -h|--yardim)    kullanim_goster ;;
        -v|--surum)     echo "Pardus Ağ Tanılama Aracı $SURUM" ;;
        *)
            hata_ver "Bilinmeyen parametre: $1. Kullanılabilir parametreler için: $(basename "$0") --yardim" \
                "$KOD_HATALI_GIRDI"
            ;;
    esac
}

main "$@"
