#!/usr/bin/env bash
#
# Ortak yardımcı fonksiyonlar: günlük (log) tutma ve hata mesajları.
# Bu dosya doğrudan çalıştırılmaz, agtani.sh tarafından source edilir.

# Çıkış kodları
readonly KOD_HATALI_GIRDI=2
readonly KOD_EKSIK_BAGIMLILIK=3
readonly KOD_YETKI_YOK=4

# Varsayılan log dosyası; ayar dosyası ve ortam değişkeni bunu değiştirebilir
LOG_DOSYASI="$PROJE_DIZINI/logs/agtani.log"

# Log dosyasına tarihli bir satır ekler.
# Kullanım: log_yaz <SEVİYE> <mesaj...>   (SEVİYE: BILGI, UYARI, HATA)
log_yaz() {
    local seviye="$1"
    shift
    local dizin
    dizin="$(dirname "$LOG_DOSYASI")"

    if [[ ! -d "$dizin" ]] && ! mkdir -p "$dizin" 2>/dev/null; then
        echo "UYARI: Log dizini oluşturulamadı: $dizin" >&2
        return 1
    fi
    printf '%s [%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$seviye" "$*" >> "$LOG_DOSYASI"
}

# Hata mesajını ekrana ve loga yazar, verilen kodla çıkar.
# Kullanım: hata_ver <mesaj> [çıkış_kodu]
hata_ver() {
    local mesaj="$1"
    local kod="${2:-1}"

    echo "HATA: $mesaj" >&2
    log_yaz "HATA" "$mesaj"
    exit "$kod"
}

# Uyarı mesajını ekrana ve loga yazar, çalışmaya devam eder.
uyari_ver() {
    echo "UYARI: $1" >&2
    log_yaz "UYARI" "$1"
}
