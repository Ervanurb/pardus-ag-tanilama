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
# satırının GUI'yi başlatan terminale düşmesini engeller.
gui_islemi_durdur() {
    {
        surec_agacini_durdur "$1"
        wait "$1"
    } 2>/dev/null
}

# Bir işlemi arka planda çalıştırırken hareketli bir bekleme çubuğu gösterir.
# Ne kadar süreceği bilinmeyen işlemler (tek sunucu, rapor) için kullanılır.
# Yalnızca İptal edilirse 1 döner (işlem durdurulur). İşlemin kendi çıkış kodu
# döndürülmez: başarısız sunucu varken de 1 döndüğü için İptal ile karışırdı.
# Sonuç ve hatalar ARAYUZ_CIKTI / ARAYUZ_HATA dosyalarından okunur.
# Kullanım: gui_bekleyerek_calistir <mesaj> <fonksiyon> [argüman...]
gui_bekleyerek_calistir() {
    local mesaj="$1" pid
    shift

    arayuz_calistir "$@" &
    pid=$!

    # İşlem sürdükçe pencereye satır gönderilir; bitince 100 yazılır ve pencere kapanır
    {
        while kill -0 "$pid" 2>/dev/null; do
            echo "# $mesaj"
            sleep 0.5
        done
        echo 100
    } | gui --progress --pulsate --auto-close --title="$GUI_BASLIK - Lütfen bekleyin" \
            --text="$mesaj" --width=420

    if (( PIPESTATUS[1] != 0 )); then
        gui_islemi_durdur "$pid"
        log_yaz "BILGI" "GUI: işlem kullanıcı tarafından iptal edildi"
        return 1
    fi
    wait "$pid"
    return 0
}

# --- Ekranlar ----------------------------------------------------------------

gui_ag_bilgisi() {
    arayuz_calistir ag_bilgisi_goster
    gui_sonuc_goster "Ağ Bilgileri"
}

# Sunucu listesini, kaç sunucunun bittiğini gösteren bir ilerleme çubuğuyla kontrol eder.
# Kontrol arka planda sonuç satırlarını (sekmeyle ayrılmış, ilk alan sunucu adı) bir
# dosyaya yazar; ilerleme bu dosyadaki farklı sunucu adlarından hesaplanır.
gui_liste_kontrol() {
    local dosya="$1" ham="$ARAYUZ_GECICI/ham.txt"
    local toplam pid baslayan son

    # Yorum ve boş olmayan satırlar: kontrol edilecek sunucu sayısının üst sınırı
    # (hatalı satırlar atlanacağı için gerçek sayı daha az olabilir; sonda %100 yazılır)
    toplam="$(grep -cvE '^[[:space:]]*(#|$)' "$dosya" 2>/dev/null)"
    (( toplam > 0 )) || toplam=1

    ( sunucu_listesi_kontrol "$dosya" ) > "$ham" 2> "$ARAYUZ_HATA" &
    pid=$!

    {
        while kill -0 "$pid" 2>/dev/null; do
            # Sonuç yazmaya başlamış sunucu sayısı; sonuncusu hâlâ kontrol ediliyor olabilir
            baslayan="$(cut -f1 "$ham" | uniq | wc -l)"
            son="$(tail -n 1 "$ham" | cut -f1)"
            echo $(( (baslayan > 0 ? baslayan - 1 : 0) * 100 / toplam ))
            echo "# Kontrol ediliyor: ${son:-ilk sunucu} ($baslayan/$toplam)"
            sleep 0.3
        done
        echo 100
    } | gui --progress --auto-close --percentage=0 --width=460 \
            --title="$GUI_BASLIK - Sunucu Kontrolü" --text="Sunucular kontrol ediliyor: $(basename "$dosya")"

    if (( PIPESTATUS[1] != 0 )); then
        gui_islemi_durdur "$pid"
        log_yaz "BILGI" "GUI: sunucu kontrolü kullanıcı tarafından iptal edildi"
        gui_bilgi_goster "Sunucu Kontrolü" "Kontrol iptal edildi."
        return 1
    fi
    wait "$pid"

    # Ham sonuçlar CLI'deki tabloyla aynı biçime çevrilir
    kontrol_sonuclarini_goster < "$ham" > "$ARAYUZ_CIKTI"
    gui_sonuc_goster "Sunucu Kontrolü: $(basename "$dosya")"
}

# Dosya seçme penceresiyle başka bir liste dosyası seçtirip kontrol eder.
gui_baska_liste() {
    local dosya
    dosya="$(gui --file-selection --title="$GUI_BASLIK - Sunucu listesi seçin" \
        --filename="$(dirname "$SUNUCU_LISTESI")/" \
        --file-filter="Metin dosyaları | *.txt *.list" --file-filter="Tüm dosyalar | *")" || return 0
    gui_liste_kontrol "$dosya"
}

# Form penceresinden adres ve portları alıp tek bir sunucuyu kontrol eder.
# Girdiler CLI'deki liste satırlarıyla aynı fonksiyonlarla doğrulanır.
gui_tek_sunucu() {
    local girdi adres port_metni

    girdi="$(gui --forms --title="$GUI_BASLIK - Tek Sunucu" --width=440 \
        --text="Kontrol edilecek sunucu" --separator="|" \
        --add-entry="Adres (IPv4 ya da alan adı)" \
        --add-entry="TCP portları (virgülle, isteğe bağlı)")" || return 0
    IFS='|' read -r adres port_metni <<< "$girdi"
    adres="${adres// /}"

    if ! adres_gecerli_mi "$adres"; then
        gui_hata_goster "Geçersiz adres: '$adres'

IPv4 adresi (ör. 8.8.8.8) ya da alan adı (ör. pardus.org.tr) girin."
        log_yaz "UYARI" "GUI: geçersiz adres girildi: '$adres'"
        return 1
    fi
    if ! port_metnini_coz "$port_metni"; then
        gui_hata_goster "Geçersiz port: '$ARAYUZ_HATALI_PORT'

Port 1 ile 65535 arasında bir sayı olmalı."
        return 1
    fi

    gui_bekleyerek_calistir "$adres kontrol ediliyor..." tek_sunucu_tablosu "$adres" "${ARAYUZ_PORTLAR[@]}" \
        || return 0
    gui_sonuc_goster "Sunucu Kontrolü: $adres"
}

gui_sunucu_menusu() {
    local secim

    while true; do
        secim="$(gui_menu "Sunucu Kontrolü" "Ping, isim çözümleme (DNS) ve port kontrolü:" 300 "Geri" \
            "1" "Sunucu listesini kontrol et ($(basename "$SUNUCU_LISTESI"))" \
            "2" "Başka bir liste dosyası seç ve kontrol et" \
            "3" "Tek bir sunucu kontrol et")" || return 0

        case "$secim" in
            1) gui_liste_kontrol "$SUNUCU_LISTESI" ;;
            2) gui_baska_liste ;;
            3) gui_tek_sunucu ;;
        esac
    done
}

# İnternet sihirbazını, hangi adımda olduğunu gösteren bir ilerleme çubuğuyla çalıştırır.
# Sihirbaz her adımın sonucunu bir satır olarak yazdığı için ilerleme satır sayısından
# hesaplanır; sıradaki adımın başlığı pencerede gösterilir.
gui_sihirbaz() {
    local ham="$ARAYUZ_GECICI/sihirbaz.txt"
    local toplam=${#SIHIRBAZ_ADIMLARI[@]} pid biten sonraki

    ( internet_sihirbazi ) > "$ham" 2> "$ARAYUZ_HATA" &
    pid=$!

    {
        while kill -0 "$pid" 2>/dev/null; do
            biten="$(grep -c '^[0-9]' "$ham")"
            if (( biten < toplam )); then
                sonraki="${SIHIRBAZ_BASLIK[${SIHIRBAZ_ADIMLARI[$biten]}]}"
                echo $(( biten * 100 / toplam ))
                echo "# Adım $((biten + 1))/$toplam: $sonraki"
            fi
            sleep 0.3
        done
        echo 100
    } | gui --progress --auto-close --percentage=0 --width=460 \
            --title="$GUI_BASLIK - İnternet Sorunu Tanılama" --text="İnternet bağlantısı kontrol ediliyor..."

    if (( PIPESTATUS[1] != 0 )); then
        gui_islemi_durdur "$pid"
        log_yaz "BILGI" "GUI: sihirbaz kullanıcı tarafından iptal edildi"
        return 1
    fi
    wait "$pid"

    sihirbaz_sonucunu_goster < "$ham" > "$ARAYUZ_CIKTI"
    gui_sonuc_goster "İnternet Sorunu Tanılama"
}

gui_portlar() {
    arayuz_calistir dinlenen_portlari_goster
    gui_sonuc_goster "Dinlenen Portlar"
}

# Rapor oluşturur ve rapor dosyasının içeriğini gösterir.
gui_rapor() {
    local rapor_dosyasi gosterilecek="$ARAYUZ_GECICI/rapor.txt"

    gui_bekleyerek_calistir "Rapor hazırlanıyor: ağ bilgileri toplanıyor ve sunucular kontrol ediliyor..." \
        rapor_olustur || return 0
    if arayuz_hata_var_mi; then
        gui_hata_goster "$(arayuz_hata_metni)"
        return 1
    fi

    # rapor_olustur stdout'a yalnızca dosyanın yolunu yazar
    rapor_dosyasi="$(head -n 1 "$ARAYUZ_CIKTI")"
    rapor_ekran_metni "$rapor_dosyasi" > "$gosterilecek"
    gui_metin_goster "Rapor: $(basename "$rapor_dosyasi")" "$gosterilecek"
}

# Rapor görevini ekler ya da aralığını değiştirir. Aralık kaydırma çubuğuyla seçilir,
# bu yüzden 1-59 dışında bir değer girilemez; cron_ekle yine de kendi doğrulamasını yapar.
gui_cron_ekle() {
    local dakika mevcut
    # Görev varsa şu anki aralık başlangıç değeri olur
    mevcut="$(cron_satiri | sed -nE 's|^\*/([0-9]+) .*|\1|p')"

    dakika="$(gui --scale --title="$GUI_BASLIK - Zamanlama" --width=440 \
        --text="Rapor kaç dakikada bir oluşturulsun?" \
        --min-value=1 --max-value=59 --step=1 --value="${mevcut:-30}")" || return 0

    arayuz_calistir cron_ekle "$dakika"
    gui_sonuc_goster "Zamanlama" kisa
}

# Rapor görevini onay alarak kaldırır.
gui_cron_kaldir() {
    if [[ -z "$(cron_satiri)" ]]; then
        gui_bilgi_goster "Zamanlama" "Rapor görevi cron'da tanımlı değil, kaldırılacak bir şey yok."
        return 0
    fi
    gui --question --title="$GUI_BASLIK - Zamanlama" --no-markup --width=420 \
        --text="Rapor görevi cron'dan kaldırılsın mı?
Crontab'daki diğer görevlerinize dokunulmaz." || return 0

    arayuz_calistir cron_kaldir
    gui_sonuc_goster "Zamanlama" kisa
}

gui_cron_menusu() {
    local secim durum

    while true; do
        # Listenin üstünde güncel durum gösterilir (her dönüşte yeniden okunur)
        durum="$(cron_durumu 2>&1)"
        secim="$(gui_menu "Zamanlama (cron)" "$durum" 280 "Geri" \
            "1" "Rapor görevini ekle / aralığını değiştir" \
            "2" "Rapor görevini kaldır")" || return 0

        case "$secim" in
            1) gui_cron_ekle ;;
            2) gui_cron_kaldir ;;
        esac
    done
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
        secim="$(gui_menu "Ana Menü" "Yapmak istediğiniz işlemi seçin:" 380 "Çıkış" \
            "1" "Ağ bilgileri (IP, ağ geçidi, DNS)" \
            "2" "İnternet sorunu tanılama sihirbazı" \
            "3" "Sunucu kontrolü (ping, DNS, port)" \
            "4" "Dinlenen portlar ve programlar" \
            "5" "Rapor oluştur" \
            "6" "Zamanlama (cron ile otomatik rapor)" \
            "7" "Ayarları göster")" || break

        case "$secim" in
            1) gui_ag_bilgisi ;;
            2) gui_sihirbaz ;;
            3) gui_sunucu_menusu ;;
            4) gui_portlar ;;
            5) gui_rapor ;;
            6) gui_cron_menusu ;;
            7) gui_ayarlar ;;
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
