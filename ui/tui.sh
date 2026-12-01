#!/usr/bin/env bash
#
# Terminal arayüzü (whiptail).
# Ağ işlerini kendisi yapmaz: lib/ altındaki fonksiyonları çağırır ve çıktılarını
# whiptail pencerelerinde gösterir. CLI ile aynı fonksiyonlar kullanılır.
# Bu dosya agtani.sh --tui tarafından source edilir.

# Terminal bu boyuttan küçükse tablolar sığmaz
readonly TUI_EN_AZ_SATIR=20
readonly TUI_EN_AZ_SUTUN=80

TUI_GECICI=""   # geçici dosyaların dizini (çıkışta silinir)
TUI_CIKTI=""    # son işlemin stdout'u
TUI_HATA=""     # son işlemin stderr'i (uyarı ve hata mesajları)
TUI_YUKSEKLIK=0
TUI_GENISLIK=0

# whiptail'i ortak arka başlıkla çağırır.
# whiptail seçimi stderr'e yazar; 3>&1 1>&2 2>&3 ile stdout'a alınır ki
# secim="$(tui --menu ...)" biçiminde okunabilsin. Ekran çizimi stderr'den devam eder.
tui() {
    whiptail --backtitle "Pardus Ağ Tanılama Aracı $SURUM" "$@" 3>&1 1>&2 2>&3
}

# Büyük metin pencerelerinin boyutunu terminale göre ayarlar.
tui_boyut_hesapla() {
    local satir sutun
    satir="$(tput lines 2>/dev/null || echo 24)"
    sutun="$(tput cols 2>/dev/null || echo 80)"

    TUI_YUKSEKLIK=$((satir - 4))
    TUI_GENISLIK=$((sutun - 4))
    # Çok geniş ekranda pencere okunaksız uzamasın
    (( TUI_GENISLIK > 120 )) && TUI_GENISLIK=120
}

# Bekleme mesajı gösterir, kullanıcıdan tuş beklemez.
# TERM=ansi: bazı terminallerde (GNOME Terminal) whiptail --infobox ekranı
# hemen temizlediği için mesaj görünmez; ansi kipi bunu engeller.
tui_bekle() {
    TERM=ansi whiptail --backtitle "Pardus Ağ Tanılama Aracı $SURUM" \
        --title "Lütfen bekleyin" --infobox "$1" 8 60
}

# Hata penceresi.
tui_hata_goster() {
    tui --title "Hata" --msgbox "$1" 12 76
}

# Bir işlemi alt kabukta çalıştırır; stdout ve stderr ayrı dosyalara yazılır.
# hata_ver alt kabukta exit yaptığı için arayüz kapanmaz, yalnızca çıkış kodu döner.
# Kullanım: tui_calistir <fonksiyon> [argüman...]
tui_calistir() {
    ( "$@" ) > "$TUI_CIKTI" 2> "$TUI_HATA"
}

# Son işlemde hata_ver çağrıldı mı? (stderr'de "HATA:" ile başlayan satır)
# Çıkış koduna bakılmaz: kontrol fonksiyonları başarısız sunucu için de 1 döner,
# bu bir program hatası değildir.
tui_hata_var_mi() {
    grep -q '^HATA: ' "$TUI_HATA"
}

# Son işlemin sonucunu gösterir.
# Hata varsa hata penceresi açılır; yoksa uyarılar çıktının başında, kaydırılabilir
# bir metin penceresinde gösterilir. "kisa" verilirse küçük mesaj kutusu kullanılır.
# Kullanım: tui_sonuc_goster <başlık> [kisa]
tui_sonuc_goster() {
    local baslik="$1" bicim="${2:-}"
    local gosterilecek="$TUI_GECICI/goster.txt"

    if tui_hata_var_mi; then
        tui_hata_goster "$(sed 's/^HATA: //' "$TUI_HATA")"
        return 1
    fi

    {
        if [[ -s "$TUI_HATA" ]]; then
            cat "$TUI_HATA"
            echo
        fi
        cat "$TUI_CIKTI"
    } > "$gosterilecek"

    if [[ "$bicim" == "kisa" ]]; then
        tui --title "$baslik" --msgbox "$(cat "$gosterilecek")" 12 76
    else
        tui_metin_goster "$baslik" "$gosterilecek"
    fi
}

# Dosyayı metin penceresinde gösterir. Pencere yüksekliği içeriğe göre ayarlanır
# (kısa çıktı için ekranı kaplayan boş pencere açılmaz), terminali aşmaz.
# Metin sığmazsa kaydırma açılır. Kaydırma kipinde Enter pencereyi kapatmaz
# (odak metindedir), bu yüzden başlıkta nasıl kapatılacağı yazılır.
# Kullanım: tui_metin_goster <başlık> <dosya>
tui_metin_goster() {
    local baslik="$1" dosya="$2" yukseklik
    # 8 satır: çerçeve, üst boşluk, düğme ve çevresindeki boşluklar
    yukseklik=$(( $(wc -l < "$dosya") + 8 ))

    if (( yukseklik <= TUI_YUKSEKLIK )); then
        tui --title "$baslik" --textbox "$dosya" "$yukseklik" "$TUI_GENISLIK"
    else
        tui --title "$baslik  (↑↓ kaydır, Tab ile Tamam)" --scrolltext \
            --textbox "$dosya" "$TUI_YUKSEKLIK" "$TUI_GENISLIK"
    fi
}

# --- Ekranlar ----------------------------------------------------------------

tui_ag_bilgisi() {
    tui_calistir ag_bilgisi_goster
    tui_sonuc_goster "Ağ Bilgileri"
}

tui_ayarlar() {
    tui_calistir ayarlari_goster
    {
        echo
        echo "Ayar dosyası: ${AGTANI_AYAR:-$PROJE_DIZINI/agtani.conf}"
        echo "Her ayar AGTANI_<AYAR> ortam değişkeniyle ezilebilir."
    } >> "$TUI_CIKTI"
    tui_sonuc_goster "Geçerli Ayarlar"
}

# --- Ana menü ----------------------------------------------------------------

tui_ana_menu() {
    local secim="1"

    while true; do
        # İptal (Esc) ya da Çıkış seçilirse döngü biter.
        # --default-item: bir ekrandan dönünce imleç son seçilen maddede kalır.
        secim="$(tui --title "Ana Menü" --cancel-button "Çıkış" --default-item "$secim" --menu \
            "Yapmak istediğiniz işlemi seçin:" 16 64 7 \
            "1" "Ağ bilgileri (IP, ağ geçidi, DNS)" \
            "2" "Ayarları göster" \
            "0" "Çıkış")" || break

        case "$secim" in
            1) tui_ag_bilgisi ;;
            2) tui_ayarlar ;;
            0) break ;;
        esac
    done
}

# TUI'yi başlatır: terminal ve boyut kontrolü, geçici dosyalar, ana menü.
tui_baslat() {
    local satir sutun

    # whiptail etkileşimli bir terminal ister (cron ya da yönlendirilmiş çıktı olmaz)
    if [[ ! -t 0 || ! -t 1 ]]; then
        hata_ver "Terminal arayüzü etkileşimli bir terminalde çalıştırılmalı. Komut satırı için: $(basename "$0") --yardim" \
            "$KOD_HATALI_GIRDI"
    fi

    satir="$(tput lines 2>/dev/null || echo 0)"
    sutun="$(tput cols 2>/dev/null || echo 0)"
    if (( satir < TUI_EN_AZ_SATIR || sutun < TUI_EN_AZ_SUTUN )); then
        hata_ver "Terminal en az ${TUI_EN_AZ_SUTUN}x${TUI_EN_AZ_SATIR} olmalı (şu an ${sutun}x${satir}). Pencereyi büyütüp tekrar deneyin." \
            "$KOD_HATALI_GIRDI"
    fi

    if ! TUI_GECICI="$(mktemp -d 2>> "$LOG_DOSYASI")"; then
        hata_ver "Geçici dizin oluşturulamadı, ayrıntı için: $LOG_DOSYASI"
    fi
    TUI_CIKTI="$TUI_GECICI/cikti.txt"
    TUI_HATA="$TUI_GECICI/hata.txt"
    # Çıkışta (Ctrl+C dahil) geçici dosyaları sil ve ekranı temizle
    trap 'rm -rf "$TUI_GECICI"; clear' EXIT

    tui_boyut_hesapla
    log_yaz "BILGI" "Terminal arayüzü açıldı"
    tui_ana_menu
    log_yaz "BILGI" "Terminal arayüzü kapatıldı"
}
