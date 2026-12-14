#!/usr/bin/env bash
#
# Ortak yardımcı fonksiyonlar: günlük (log) tutma, hata mesajları, ayar okuma,
# bağımlılık ve yetki kontrolleri.
# Bu dosya doğrudan çalıştırılmaz, agtani.sh tarafından source edilir.
#
# SC2034: Buradaki ayar değişkenleri ve sabitler, bu dosyayı source eden diğer dosyalarda
# kullanılır. Dosya tek başına kontrol edildiğinde ShellCheck bunu göremez.
# shellcheck disable=SC2034

# Çıkış kodları
readonly KOD_HATALI_GIRDI=2
readonly KOD_EKSIK_BAGIMLILIK=3
readonly KOD_YETKI_YOK=4

# Varsayılan ayarlar. Öncelik sırası: varsayılan < agtani.conf < AGTANI_<AYAR> ortam değişkeni
LOG_DOSYASI="$PROJE_DIZINI/logs/agtani.log"
RAPOR_DIZINI="$PROJE_DIZINI/raporlar"
SUNUCU_LISTESI="$PROJE_DIZINI/sunucular.txt"
ZAMAN_ASIMI=3
PING_SAYISI=3
YAVAS_ESIK=200
BILDIRIM="evet"
IZINLI_PORTLAR=""
HTTP_ESIK=2000
SERTIFIKA_GUN=14
GECMIS_DOSYASI="$PROJE_DIZINI/raporlar/gecmis.csv"
GECMIS_GUN=30

# Ayar dosyasında ve ortam değişkenlerinde kabul edilen anahtarlar
AYAR_ANAHTARLARI=(LOG_DOSYASI RAPOR_DIZINI SUNUCU_LISTESI ZAMAN_ASIMI PING_SAYISI YAVAS_ESIK BILDIRIM IZINLI_PORTLAR HTTP_ESIK SERTIFIKA_GUN GECMIS_DOSYASI GECMIS_GUN)
# Bu anahtarlar dosya yoludur; göreli yazılırsa proje dizinine göre çözülür
YOL_AYARLARI=(LOG_DOSYASI RAPOR_DIZINI SUNUCU_LISTESI GECMIS_DOSYASI)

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

# Değerin pozitif bir tam sayı olup olmadığını kontrol eder.
sayi_mi() {
    [[ "$1" =~ ^[1-9][0-9]*$ ]]
}

# "22,53,631" biçimindeki port listesi geçerli mi? (her port 1-65535)
port_listesi_gecerli_mi() {
    local port portlar
    [[ "$1" =~ ^[0-9]+(,[0-9]+)*$ ]] || return 1
    IFS=',' read -r -a portlar <<< "$1"
    for port in "${portlar[@]}"; do
        [[ $((10#$port)) -ge 1 && $((10#$port)) -le 65535 ]] || return 1
    done
}

# Değer dizide var mı? Kullanım: dizide_var_mi <değer> <dizi elemanları...>
dizide_var_mi() {
    local aranan="$1"
    shift
    local eleman
    for eleman in "$@"; do
        [[ "$eleman" == "$aranan" ]] && return 0
    done
    return 1
}

# Tek bir ayarı doğrulayıp ilgili değişkene atar.
# Kullanım: ayar_ata <anahtar> <değer> <kaynak açıklaması>
ayar_ata() {
    local anahtar="$1" deger="$2" kaynak="$3"

    if ! dizide_var_mi "$anahtar" "${AYAR_ANAHTARLARI[@]}"; then
        uyari_ver "Bilinmeyen ayar atlandı ($kaynak): $anahtar"
        return 1
    fi

    case "$anahtar" in
        ZAMAN_ASIMI|PING_SAYISI|YAVAS_ESIK|HTTP_ESIK|SERTIFIKA_GUN|GECMIS_GUN)
            if ! sayi_mi "$deger"; then
                uyari_ver "$anahtar pozitif bir tam sayı olmalı ($kaynak): '$deger'. Varsayılan kullanılıyor: ${!anahtar}"
                return 1
            fi
            ;;
        BILDIRIM)
            if [[ ! "$deger" =~ ^(evet|hayir|hayır)$ ]]; then
                uyari_ver "BILDIRIM 'evet' ya da 'hayır' olmalı ($kaynak): '$deger'. Varsayılan kullanılıyor: ${!anahtar}"
                return 1
            fi
            ;;
        IZINLI_PORTLAR)
            # Boş bırakılabilir (kontrol kapalı); doluysa virgülle ayrılmış 1-65535 arası portlar
            deger="${deger// /}"
            if [[ -n "$deger" ]] && ! port_listesi_gecerli_mi "$deger"; then
                uyari_ver "IZINLI_PORTLAR virgülle ayrılmış port numaraları olmalı, ör. 22,53,631 ($kaynak): '$deger'. Kontrol kapalı."
                IZINLI_PORTLAR=""
                return 1
            fi
            ;;
    esac

    # Göreli yolları proje dizinine göre çöz (cron farklı dizinden çalıştırır)
    if dizide_var_mi "$anahtar" "${YOL_AYARLARI[@]}" && [[ "$deger" != /* ]]; then
        deger="$PROJE_DIZINI/$deger"
    fi

    printf -v "$anahtar" '%s' "$deger"
}

# Ayarları önce ayar dosyasından, sonra ortam değişkenlerinden yükler.
# Ayar dosyası AGTANI_AYAR ortam değişkeniyle değiştirilebilir.
ayarlari_yukle() {
    local ayar_dosyasi="${AGTANI_AYAR:-$PROJE_DIZINI/agtani.conf}"
    local anahtar deger ortam_adi

    if [[ -r "$ayar_dosyasi" ]]; then
        # Yalnızca ANAHTAR=değer biçimindeki satırlar okunur; yorumlar ve boş satırlar atlanır.
        # Değerin başındaki/sonundaki boşluk ve tırnaklar sed ile temizlenir.
        # Büyük harfler [A-Z] yerine tek tek yazılır: tr_TR.UTF-8'de 'I' bu aralığa girmez
        # ve ZAMAN_ASIMI gibi anahtarlar okunmazdı.
        local buyuk='ABCDEFGHIJKLMNOPQRSTUVWXYZ_'
        while IFS='=' read -r anahtar deger; do
            ayar_ata "$anahtar" "$deger" "$(basename "$ayar_dosyasi")"
        done < <(grep -E "^[[:space:]]*[$buyuk]+[[:space:]]*=" "$ayar_dosyasi" \
                 | sed -E "s/^[[:space:]]*([$buyuk]+)[[:space:]]*=[[:space:]]*\"?([^\"]*)\"?[[:space:]]*\$/\\1=\\2/")
    elif [[ -e "$ayar_dosyasi" ]]; then
        uyari_ver "Ayar dosyası okunamıyor (izin yok): $ayar_dosyasi. Varsayılanlar kullanılıyor."
    else
        uyari_ver "Ayar dosyası bulunamadı: $ayar_dosyasi. Varsayılanlar kullanılıyor."
    fi

    # Ortam değişkenleri ayar dosyasını ezer: AGTANI_ZAMAN_ASIMI=5 ./agtani.sh ...
    for anahtar in "${AYAR_ANAHTARLARI[@]}"; do
        ortam_adi="AGTANI_$anahtar"
        if [[ -n "${!ortam_adi:-}" ]]; then
            ayar_ata "$anahtar" "${!ortam_adi}" "ortam değişkeni $ortam_adi"
        fi
    done
}

# Geçerli ayarları (dosya ve ortam değişkenleri uygulandıktan sonra) listeler.
ayarlari_goster() {
    local anahtar
    for anahtar in "${AYAR_ANAHTARLARI[@]}"; do
        printf '%-16s %s\n' "$anahtar" "${!anahtar}"
    done
}

# Komut adı -> Pardus (Debian) paket adı. Eksik bağımlılık mesajında kurulum komutu için kullanılır.
declare -A PAKET_ADI=(
    [ip]=iproute2
    [ss]=iproute2
    [ping]=iputils-ping
    [host]=bind9-dnsutils
    [dig]=bind9-dnsutils
    [nc]=netcat-openbsd
    [whiptail]=whiptail
    [zenity]=zenity
    [yad]=yad
    [crontab]=cron
    [curl]=curl
    [openssl]=openssl
)

# Her kipte gereken ağ komutları
TEMEL_KOMUTLAR=(ip ss ping host nc)

# Verilen komutların sistemde olup olmadığını kontrol eder.
# Eksik varsa hangi paketin kurulacağını söyleyip çıkar.
# Kullanım: bagimlilik_kontrol <komut...>
bagimlilik_kontrol() {
    local eksikler=() komut paketler

    for komut in "$@"; do
        if ! command -v "$komut" >/dev/null 2>&1; then
            eksikler+=("$komut")
        fi
    done

    if [[ ${#eksikler[@]} -gt 0 ]]; then
        paketler="$(for komut in "${eksikler[@]}"; do echo "${PAKET_ADI[$komut]:-$komut}"; done \
                    | sort -u | tr '\n' ' ')"
        hata_ver "Eksik bağımlılık: ${eksikler[*]}. Kurmak için: sudo apt install ${paketler% }" \
            "$KOD_EKSIK_BAGIMLILIK"
    fi
}

# Betik root yetkisiyle mi çalışıyor?
root_mu() {
    [[ $EUID -eq 0 ]]
}

# Root yetkisi zorunlu olan işlemlerden önce çağrılır.
# Kullanım: root_gerekli <işlem açıklaması>
root_gerekli() {
    if ! root_mu; then
        hata_ver "'$1' işlemi için root yetkisi gerekiyor. Şöyle çalıştırın: sudo $(basename "$0") ..." \
            "$KOD_YETKI_YOK"
    fi
}

# Masaüstüne bildirim gönderir. notify-send (libnotify-bin) varsa onu, yoksa masaüstü
# bildirim servisine doğrudan bağlanan gdbus'ı kullanır; ikisi de yoksa yalnızca loga yazar.
# Cron'da oturum veri yolunun (D-Bus) adresi tanımlı değildir; kullanıcının oturum veri yolu
# /run/user/<kullanıcı no>/bus konumundan bulunur.
# Kullanım: masaustu_bildirimi <başlık> <metin> [simge]
masaustu_bildirimi() {
    local baslik="$1" metin="$2" simge="${3:-network-idle}"
    local veri_yolu
    veri_yolu="/run/user/$(id -u)/bus"

    if [[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" && -S "$veri_yolu" ]]; then
        export DBUS_SESSION_BUS_ADDRESS="unix:path=$veri_yolu"
    fi

    if command -v notify-send >/dev/null 2>&1; then
        notify-send --app-name="Pardus Ağ Tanılama" --icon="$simge" "$baslik" "$metin" 2>> "$LOG_DOSYASI"
    elif command -v gdbus >/dev/null 2>&1; then
        # Notify(uygulama, değiştirilecek no, simge, başlık, metin, eylemler, ipuçları, süre ms)
        gdbus call --session --dest org.freedesktop.Notifications \
            --object-path /org/freedesktop/Notifications \
            --method org.freedesktop.Notifications.Notify \
            "Pardus Ağ Tanılama" 0 "$simge" "$baslik" "$metin" "[]" "{}" 10000 \
            > /dev/null 2>> "$LOG_DOSYASI"
    else
        log_yaz "UYARI" "Bildirim gönderilemedi: notify-send ya da gdbus yok (sudo apt install libnotify-bin)"
        return 1
    fi
}
