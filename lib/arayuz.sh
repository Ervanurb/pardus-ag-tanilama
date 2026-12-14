#!/usr/bin/env bash
#
# TUI (whiptail) ve GUI (yad ya da Zenity) kiplerinin ortak yardımcıları.
# Arayüzler ağ işlerini kendileri yapmaz; lib/ fonksiyonlarını buradaki yardımcılarla
# alt kabukta çalıştırır ve çıktıyı kendi pencerelerinde gösterir.
# Bu dosya yalnızca --tui ve --gui kiplerinde source edilir.
#
# SC2034: ARAYUZ_* değişkenleri ui/tui.sh, ui/gui.sh ve ui/yad.sh'de okunur. Dosya tek başına
# kontrol edildiğinde ShellCheck bunu göremez.
# shellcheck disable=SC2034

ARAYUZ_GECICI=""   # geçici dosyaların dizini (çıkışta silinir)
ARAYUZ_CIKTI=""    # son işlemin stdout'u
ARAYUZ_HATA=""     # son işlemin stderr'i (uyarı ve hata mesajları)
ARAYUZ_PORTLAR=()  # port_metnini_coz sonucu
ARAYUZ_HATALI_PORT=""

# Geçici dizini oluşturur ve çıkışta (Ctrl+C dahil) silinmesini sağlar.
# Kullanım: arayuz_hazirla [çıkışta ayrıca çalışacak komut]
arayuz_hazirla() {
    if ! ARAYUZ_GECICI="$(mktemp -d 2>> "$LOG_DOSYASI")"; then
        hata_ver "Geçici dizin oluşturulamadı, ayrıntı için: $LOG_DOSYASI"
    fi
    ARAYUZ_CIKTI="$ARAYUZ_GECICI/cikti.txt"
    ARAYUZ_HATA="$ARAYUZ_GECICI/hata.txt"
    # shellcheck disable=SC2064  # dizin adı şimdi açılmalı
    trap "rm -rf '$ARAYUZ_GECICI'; ${1:-:}" EXIT
}

# Bir işlemi alt kabukta çalıştırır; stdout ve stderr ayrı dosyalara yazılır.
# hata_ver alt kabukta exit yaptığı için arayüz kapanmaz, yalnızca çıkış kodu döner.
# Kullanım: arayuz_calistir <fonksiyon> [argüman...]
arayuz_calistir() {
    ( "$@" ) > "$ARAYUZ_CIKTI" 2> "$ARAYUZ_HATA"
}

# Bir sürecin bütün alt süreçlerini (ping, nc ve onları çalıştıran alt kabuklar) en
# alttan başlayarak, sonra sürecin kendisini durdurur. Rapor gibi işlemlerde ping bir
# alt kabuğun da altında çalıştığı için yalnızca doğrudan çocuklar yetmez.
surec_agacini_durdur() {
    local cocuk
    for cocuk in $(pgrep -P "$1"); do
        surec_agacini_durdur "$cocuk"
    done
    kill -TERM "$1" 2>/dev/null
}

# Arka planda çalışan işlemi durdurur ve bitmesini bekler.
# Süslü parantezin 2>/dev/null'u, bash'in öldürülen iş için yazdığı "Sonlandırıldı"
# satırının grafik arayüzü başlatan terminale düşmesini engeller.
arayuz_islemi_durdur() {
    {
        surec_agacini_durdur "$1"
        wait "$1"
    } 2>/dev/null
}

# Son işlemde hata_ver çağrıldı mı? (stderr'de "HATA:" ile başlayan satır)
# Çıkış koduna bakılmaz: kontrol fonksiyonları başarısız sunucu için de 1 döner,
# bu bir program hatası değildir.
arayuz_hata_var_mi() {
    grep -q '^HATA: ' "$ARAYUZ_HATA"
}

# Hata penceresinde gösterilecek metin ("HATA: " öneki atılır).
arayuz_hata_metni() {
    sed 's/^HATA: //' "$ARAYUZ_HATA"
}

# Son işlemin sonucunu gösterilecek tek bir metin olarak yazar:
# varsa uyarılar başta, ardından çıktı.
arayuz_sonuc_metni() {
    if [[ -s "$ARAYUZ_HATA" ]]; then
        cat "$ARAYUZ_HATA"
        echo
    fi
    cat "$ARAYUZ_CIKTI"
}

# Oluşturulan raporu gösterilecek metin olarak yazar: dosyanın yeri, varsa uyarılar
# (ör. atlanan liste satırları) ve raporun kendisi.
# Kullanım: rapor_ekran_metni <rapor_dosyası>
rapor_ekran_metni() {
    echo "Rapor kaydedildi: $1"
    echo
    if [[ -s "$ARAYUZ_HATA" ]]; then
        cat "$ARAYUZ_HATA"
        echo
    fi
    cat "$1"
}

# Kullanıcının yazdığı port listesini ("80, 443") ARAYUZ_PORTLAR dizisine çevirir.
# Boş metin geçerlidir (port kontrolü yapılmaz). Geçersiz port varsa 1 döner ve
# hatalı değer ARAYUZ_HATALI_PORT'ta kalır.
port_metnini_coz() {
    local metin="${1// /}" port
    ARAYUZ_PORTLAR=()
    ARAYUZ_HATALI_PORT=""
    [[ -z "$metin" ]] && return 0

    IFS=',' read -r -a ARAYUZ_PORTLAR <<< "$metin"
    for port in "${ARAYUZ_PORTLAR[@]}"; do
        if ! port_gecerli_mi "$port"; then
            ARAYUZ_HATALI_PORT="$port"
            log_yaz "UYARI" "Arayüz: geçersiz port girildi: '$port'"
            return 1
        fi
    done
}

# Sunucu listesini kontrol edip tabloyu yazar (CLI'deki tabloyla aynı).
liste_kontrol_tablosu() {
    sunucu_listesi_kontrol "$1" | kontrol_sonuclarini_goster
}

# Tek bir sunucuyu (ya da web adresini) kontrol edip tabloyu yazar.
# Kullanım: tek_sunucu_tablosu <adres ya da web adresi> [port...]
tek_sunucu_tablosu() {
    hedef_kontrol "elle-girilen" "$@" | kontrol_sonuclarini_goster
}

# Ayarlar ekranının metni.
ayarlar_metni() {
    ayarlari_goster
    echo
    echo "Ayar dosyası: ${AGTANI_AYAR:-$PROJE_DIZINI/agtani.conf}"
    echo "Her ayar AGTANI_<AYAR> ortam değişkeniyle ezilebilir."
}
