#!/usr/bin/env bash
#
# Grafik arayüz (Zenity).
# Ağ işlerini kendisi yapmaz: lib/ altındaki fonksiyonları lib/arayuz.sh yardımcılarıyla
# çağırır ve çıktılarını Zenity pencerelerinde gösterir. CLI ve TUI ile aynı fonksiyonlar
# kullanılır. Bu dosya agtani.sh --gui tarafından source edilir.

readonly GUI_BASLIK="Pardus Ağ Tanılama Aracı"
# Tablolar hizalı görünsün diye metin pencerelerinde eş aralıklı yazı tipi
readonly GUI_YAZI_TIPI="Monospace 10"

# zenity'yi ortak pencere başlığıyla çağırır. Sonra verilen --title bunu ezer.
# GTK'nin uçbirime yazdığı uyarılar ekranı kirletmesin diye log dosyasına gider.
gui() {
    zenity --title="$GUI_BASLIK" "$@" 2>> "$LOG_DOSYASI"
}

# Hata penceresi. --no-markup: dosya yollarındaki & < > karakterleri biçim kodu sanılmasın.
gui_hata_goster() {
    gui --error --title="$GUI_BASLIK - Hata" --no-markup --width=480 --text="$1"
}

# Bilgi penceresi (kısa sonuçlar için).
gui_bilgi_goster() {
    gui --info --title="$GUI_BASLIK - $1" --no-markup --width=440 --text="$2"
}

# Dosyayı kaydırılabilir, eş aralıklı yazı tipli bir metin penceresinde gösterir.
# Kullanım: gui_metin_goster <başlık> <dosya>
gui_metin_goster() {
    gui --text-info --title="$GUI_BASLIK - $1" --filename="$2" --font="$GUI_YAZI_TIPI" \
        --width=860 --height=540 --ok-label="Kapat" --cancel-label="Geri"
}

# Son işlemin sonucunu gösterir: hata varsa hata penceresi, yoksa uyarılar başta olmak
# üzere metin penceresi. "kisa" verilirse bilgi penceresi kullanılır.
# Kullanım: gui_sonuc_goster <başlık> [kisa]
gui_sonuc_goster() {
    local baslik="$1" bicim="${2:-}"
    local gosterilecek="$ARAYUZ_GECICI/goster.txt"

    if arayuz_hata_var_mi; then
        gui_hata_goster "$(arayuz_hata_metni)"
        return 1
    fi
    arayuz_sonuc_metni > "$gosterilecek"

    if [[ "$bicim" == "kisa" ]]; then
        gui_bilgi_goster "$baslik" "$(cat "$gosterilecek")"
    else
        gui_metin_goster "$baslik" "$gosterilecek"
    fi
}

# Seçim listesi gösterir, seçilen maddenin numarasını yazar.
# İlk sütun (numara) gizlidir ama seçim olarak o yazdırılır.
# İptal edilirse 1 döner.
# Kullanım: gui_menu <başlık> <açıklama> <yükseklik> <iptal_düğmesi> <no> <madde> [<no> <madde>...]
gui_menu() {
    local baslik="$1" aciklama="$2" yukseklik="$3" iptal="$4"
    shift 4
    gui --list --title="$GUI_BASLIK - $baslik" --text="$aciklama" \
        --column="No" --column="İşlem" --hide-column=1 --print-column=1 --hide-header \
        --width=480 --height="$yukseklik" --ok-label="Seç" --cancel-label="$iptal" "$@"
}

# --- Ekranlar ----------------------------------------------------------------

gui_ag_bilgisi() {
    arayuz_calistir ag_bilgisi_goster
    gui_sonuc_goster "Ağ Bilgileri"
}

gui_ayarlar() {
    arayuz_calistir ayarlar_metni
    gui_sonuc_goster "Geçerli Ayarlar"
}

# --- Ana menü ----------------------------------------------------------------

gui_ana_menu() {
    local secim

    while true; do
        # Çıkış düğmesi ya da pencereyi kapatmak döngüyü bitirir
        secim="$(gui_menu "Ana Menü" "Yapmak istediğiniz işlemi seçin:" 340 "Çıkış" \
            "1" "Ağ bilgileri (IP, ağ geçidi, DNS)" \
            "6" "Ayarları göster")" || break

        case "$secim" in
            1) gui_ag_bilgisi ;;
            6) gui_ayarlar ;;
            # Seçim yapmadan "Seç"e basılırsa menü yeniden gösterilir
        esac
    done
}

# GUI'yi başlatır: grafik oturum kontrolü, geçici dosyalar, ana menü.
gui_baslat() {
    # Zenity bir grafik oturumu ister (X11 ya da Wayland)
    if [[ -z "${DISPLAY:-}" && -z "${WAYLAND_DISPLAY:-}" ]]; then
        hata_ver "Grafik arayüz için masaüstü oturumu bulunamadı (DISPLAY ve WAYLAND_DISPLAY boş). Terminalde: $(basename "$0") --tui" \
            "$KOD_HATALI_GIRDI"
    fi

    arayuz_hazirla
    log_yaz "BILGI" "Grafik arayüz açıldı"
    gui_ana_menu
    log_yaz "BILGI" "Grafik arayüz kapatıldı"
}
