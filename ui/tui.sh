#!/usr/bin/env bash
#
# Terminal arayüzü (whiptail).
# Ağ işlerini kendisi yapmaz: lib/ altındaki fonksiyonları çağırır ve çıktılarını
# whiptail pencerelerinde gösterir. CLI ile aynı fonksiyonlar kullanılır.
# Bu dosya agtani.sh --tui tarafından source edilir.

# Terminal bu boyuttan küçükse tablolar sığmaz
readonly TUI_EN_AZ_SATIR=20
readonly TUI_EN_AZ_SUTUN=80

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
        --title "Lütfen bekleyin" --infobox "$1" 10 70
}

# Hata penceresi.
tui_hata_goster() {
    tui --title "Hata" --msgbox "$1" 12 76
}

# Son işlemin sonucunu gösterir.
# Hata varsa hata penceresi açılır; yoksa uyarılar çıktının başında, kaydırılabilir
# bir metin penceresinde gösterilir. "kisa" verilirse küçük mesaj kutusu kullanılır.
# Kullanım: tui_sonuc_goster <başlık> [kisa]
tui_sonuc_goster() {
    local baslik="$1" bicim="${2:-}"
    local gosterilecek="$ARAYUZ_GECICI/goster.txt"

    if arayuz_hata_var_mi; then
        tui_hata_goster "$(arayuz_hata_metni)"
        return 1
    fi
    arayuz_sonuc_metni > "$gosterilecek"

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
    arayuz_calistir ag_bilgisi_goster
    tui_sonuc_goster "Ağ Bilgileri"
}

tui_liste_kontrol() {
    local dosya="$1"
    tui_bekle "Sunucular kontrol ediliyor: $(basename "$dosya")\n\nHer sunucu için ping ve port denemesi birkaç saniye sürebilir."
    arayuz_calistir liste_kontrol_tablosu "$dosya"
    tui_sonuc_goster "Sunucu Kontrolü: $(basename "$dosya")"
}

# Kullanıcıdan liste dosyasının yolunu alır.
tui_baska_liste() {
    local dosya
    dosya="$(tui --title "Liste Dosyası" --inputbox \
        "Kontrol edilecek sunucu listesinin yolu:\n(biçim: ad adres [port1,port2] — her satırda bir sunucu)" \
        11 76 "$SUNUCU_LISTESI")" || return 0

    if [[ -z "$dosya" ]]; then
        tui_hata_goster "Dosya yolu boş bırakılamaz."
        return 1
    fi
    # ~ kabuk tarafından açılmaz (tırnak içinde geldi); elle açılır
    dosya="${dosya/#\~/$HOME}"
    tui_liste_kontrol "$dosya"
}

# Kullanıcıdan adres ve portları alıp tek bir sunucuyu kontrol eder.
# Girdiler CLI'deki liste satırlarıyla aynı fonksiyonlarla doğrulanır.
tui_tek_sunucu() {
    local adres port_metni

    adres="$(tui --title "Tek Sunucu" --inputbox \
        "Sunucu adresi (IPv4, alan adı ya da web adresi):\nör. pardus.org.tr ya da https://pardus.org.tr/" 10 70)" || return 0
    if ! hedef_gecerli_mi "$adres"; then
        tui_hata_goster "Geçersiz adres: '$adres'\n\nIPv4 adresi (ör. 8.8.8.8), alan adı (ör. pardus.org.tr) ya da web adresi (ör. https://pardus.org.tr/) girin."
        log_yaz "UYARI" "TUI: geçersiz adres girildi: '$adres'"
        return 1
    fi

    port_metni="$(tui --title "Tek Sunucu" --inputbox \
        "Kontrol edilecek TCP portları (virgülle ayırın, ör. 80,443).\nBoş bırakılırsa yalnızca DNS ve ping kontrol edilir:" 10 70)" || return 0
    if ! port_metnini_coz "$port_metni"; then
        tui_hata_goster "Geçersiz port: '$ARAYUZ_HATALI_PORT'\n\nPort 1 ile 65535 arasında bir sayı olmalı."
        return 1
    fi

    tui_bekle "$adres kontrol ediliyor..."
    arayuz_calistir tek_sunucu_tablosu "$adres" "${ARAYUZ_PORTLAR[@]}"
    tui_sonuc_goster "Sunucu Kontrolü: $adres"
}

tui_sunucu_menusu() {
    local secim="1"

    while true; do
        secim="$(tui --title "Sunucu Kontrolü" --cancel-button "Geri" --default-item "$secim" --menu \
            "Ping, isim çözümleme (DNS) ve port kontrolü:" 14 70 3 \
            "1" "Sunucu listesini kontrol et ($(basename "$SUNUCU_LISTESI"))" \
            "2" "Başka bir liste dosyası kontrol et" \
            "3" "Tek bir sunucu kontrol et")" || return 0

        case "$secim" in
            1) tui_liste_kontrol "$SUNUCU_LISTESI" ;;
            2) tui_baska_liste ;;
            3) tui_tek_sunucu ;;
        esac
    done
}

tui_sihirbaz() {
    tui_bekle "İnternet bağlantısı adım adım kontrol ediliyor...\nArayüz, ağ geçidi, dış ağ, DNS ve web bağlantısı."
    arayuz_calistir sihirbaz_calistir
    tui_sonuc_goster "İnternet Sorunu Tanılama"
}

tui_portlar() {
    arayuz_calistir dinlenen_portlari_goster
    tui_sonuc_goster "Dinlenen Portlar"
}

# Rapor oluşturur ve rapor dosyasının içeriğini gösterir.
tui_rapor() {
    local rapor_dosyasi gosterilecek="$ARAYUZ_GECICI/rapor.txt"

    tui_bekle "Rapor hazırlanıyor...\nAğ bilgileri toplanıyor ve sunucu listesi kontrol ediliyor."
    arayuz_calistir rapor_olustur
    if arayuz_hata_var_mi; then
        tui_hata_goster "$(arayuz_hata_metni)"
        return 1
    fi

    # rapor_olustur stdout'a yalnızca dosyanın yolunu yazar
    rapor_dosyasi="$(head -n 1 "$ARAYUZ_CIKTI")"
    rapor_ekran_metni "$rapor_dosyasi" > "$gosterilecek"
    tui_metin_goster "Rapor: $(basename "$rapor_dosyasi")" "$gosterilecek"
}

# Rapor görevini ekler ya da aralığını değiştirir.
tui_cron_ekle() {
    local dakika mevcut
    # Görev varsa şu anki aralık varsayılan değer olarak gösterilir
    mevcut="$(cron_satiri | sed -nE 's|^\*/([0-9]+) .*|\1|p')"

    dakika="$(tui --title "Zamanlama" --inputbox \
        "Rapor kaç dakikada bir oluşturulsun? (1-59)\nRaporlar: $RAPOR_DIZINI" \
        10 70 "${mevcut:-30}")" || return 0

    # Doğrulama cron_ekle içinde yapılır; hatalı değer hata penceresinde gösterilir
    arayuz_calistir cron_ekle "$dakika"
    tui_sonuc_goster "Zamanlama" kisa
}

# Rapor görevini onay alarak kaldırır.
tui_cron_kaldir() {
    if [[ -z "$(cron_satiri)" ]]; then
        tui --title "Zamanlama" --msgbox "Rapor görevi cron'da tanımlı değil, kaldırılacak bir şey yok." 8 70
        return 0
    fi
    tui --title "Zamanlama" --yesno \
        "Rapor görevi cron'dan kaldırılsın mı?\nCrontab'daki diğer görevlerinize dokunulmaz." \
        9 70 || return 0

    arayuz_calistir cron_kaldir
    tui_sonuc_goster "Zamanlama" kisa
}

tui_cron_menusu() {
    local secim="1" durum

    while true; do
        # Menünün üstünde güncel durum gösterilir (her dönüşte yeniden okunur)
        durum="$(cron_durumu 2>&1)"
        secim="$(tui --title "Zamanlama (cron)" --cancel-button "Geri" --default-item "$secim" --menu \
            "$durum" 14 76 2 \
            "1" "Rapor görevini ekle / aralığını değiştir" \
            "2" "Rapor görevini kaldır")" || return 0

        case "$secim" in
            1) tui_cron_ekle ;;
            2) tui_cron_kaldir ;;
        esac
    done
}

# Erişim geçmişi: önce süre seçilir (1 / 7 / 30 gün), sonra özet tablosu gösterilir.
tui_gecmis() {
    local gun
    gun="$(tui --title "Erişim Geçmişi" --cancel-button "Geri" --default-item "7" --menu \
        "Hangi sürenin geçmişi gösterilsin?\nGeçmiş, her rapor üretildiğinde (cron ile otomatik) dolar." 13 64 3 \
        "1" "Son 24 saat" \
        "7" "Son 7 gün" \
        "30" "Son 30 gün")" || return 0
    arayuz_calistir gecmis_ozeti "$gun"
    tui_sonuc_goster "Erişim Geçmişi: son $gun gün"
}

tui_ayarlar() {
    arayuz_calistir ayarlar_metni
    tui_sonuc_goster "Geçerli Ayarlar"
}

# --- Ana menü ----------------------------------------------------------------

tui_ana_menu() {
    local secim="1"

    while true; do
        # İptal (Esc) ya da Çıkış seçilirse döngü biter.
        # --default-item: bir ekrandan dönünce imleç son seçilen maddede kalır.
        secim="$(tui --title "Ana Menü" --cancel-button "Çıkış" --default-item "$secim" --menu \
            "Yapmak istediğiniz işlemi seçin:" 18 64 9 \
            "1" "Ağ bilgileri (IP, ağ geçidi, DNS)" \
            "2" "İnternet sorunu tanılama sihirbazı" \
            "3" "Sunucu kontrolü (ping, DNS, port)" \
            "4" "Dinlenen portlar ve programlar" \
            "5" "Rapor oluştur" \
            "6" "Erişim geçmişi (erişilebilirlik, kesintiler)" \
            "7" "Zamanlama (cron ile otomatik rapor)" \
            "8" "Ayarları göster" \
            "0" "Çıkış")" || break

        case "$secim" in
            1) tui_ag_bilgisi ;;
            2) tui_sihirbaz ;;
            3) tui_sunucu_menusu ;;
            4) tui_portlar ;;
            5) tui_rapor ;;
            6) tui_gecmis ;;
            7) tui_cron_menusu ;;
            8) tui_ayarlar ;;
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

    # Çıkışta geçici dosyalar silinir ve ekran temizlenir
    arayuz_hazirla clear

    tui_boyut_hesapla
    log_yaz "BILGI" "Terminal arayüzü açıldı"
    tui_ana_menu
    log_yaz "BILGI" "Terminal arayüzü kapatıldı"
}
