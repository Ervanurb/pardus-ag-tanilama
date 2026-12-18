#!/usr/bin/env bash
#
# Grafik arayüz (yad).
# Ana pencere, simgelerden oluşan bir kontrol panelidir; her simge kendi ekranını ayrı bir
# pencerede açar (agtani.sh --gui-ekran <ekran>), panel açık kalır.
# Ağ işlerini kendisi yapmaz: lib/ fonksiyonlarını lib/arayuz.sh yardımcılarıyla çağırır.
# Sonuçlar renkli tablolarda gösterilir: başarılı yeşil, sorunlu kırmızı, yavaş turuncu.
# Bu dosya agtani.sh --gui (yad kuruluysa) ve --gui-ekran tarafından source edilir.

readonly YAD_BASLIK="Pardus Ağ Tanılama Aracı"
readonly YAD_SIMGE="network-workgroup"
readonly YAD_YAZI_TIPI="Monospace 10"

# Tablo satır renkleri
readonly RENK_YESIL="#2e7d32"
readonly RENK_KIRMIZI="#c62828"
readonly RENK_TURUNCU="#e65100"
readonly RENK_GRI="#757575"

# Ayarlar ekranındaki açıklamalar
declare -A AYAR_ACIKLAMASI=(
    [LOG_DOSYASI]="Günlük (log) dosyası"
    [RAPOR_DIZINI]="Raporların yazıldığı dizin"
    [SUNUCU_LISTESI]="Kontrol edilen sunucu listesi"
    [ZAMAN_ASIMI]="ping, nc ve DNS için zaman aşımı (saniye)"
    [PING_SAYISI]="Her sunucuya gönderilen ping paketi sayısı"
    [YAVAS_ESIK]="Ortalama gecikmesi bunu (ms) aşan sunucu yavaş sayılır"
    [BILDIRIM]="Rapor değişince masaüstü bildirimi (evet / hayır)"
    [IZINLI_PORTLAR]="Dinlenmesine izin verilen portlar (boşsa kontrol yapılmaz)"
    [HTTP_ESIK]="Web adreslerinde yanıtı bunu (ms) aşan istek uyarı verir"
    [SERTIFIKA_GUN]="SSL sertifikasının bitmesine bundan az gün kalınca uyarı verilir"
    [GECMIS_DOSYASI]="Her raporun sonuçlarının eklendiği erişim geçmişi (CSV)"
    [GECMIS_GUN]="Geçmişte bundan eski (gün) ölçümler silinir"
)

# --- Ortak pencere yardımcıları ----------------------------------------------

# yad'ı ortak başlık, simge ve konumla çağırır. GTK uyarıları log dosyasına gider.
# X11 (Wayland oturumunda XWayland) varsa onunla çalışır: yad pencereyi ortalamak için
# X11 ister, Wayland'de --center yok sayılır ve log'a GDK uyarıları düşer.
# Kullanım: yad_pencere <başlık eki> [yad seçenekleri...]
yad_pencere() {
    local baslik="$1" arka_uc=""
    shift
    [[ -n "${DISPLAY:-}" ]] && arka_uc="x11"
    GDK_BACKEND="${arka_uc:-${GDK_BACKEND:-}}" \
        yad --title="$YAD_BASLIK - $baslik" --window-icon="$YAD_SIMGE" --center "$@" 2>> "$LOG_DOSYASI"
}

# Metindeki & < > karakterlerini kaçırır: yad metinleri biçim kodu (Pango) olarak yorumlar,
# dosya yollarındaki ya da hata mesajlarındaki bu karakterler pencereyi bozmasın.
yad_kacis() {
    sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'
}

# Simgeli kısa mesaj penceresi.
# Kullanım: yad_mesaj <simge> <başlık> <metin>
yad_mesaj() {
    yad_pencere "$2" --image="$1" --text="$(yad_kacis <<< "$3")" --text-align=left \
        --width=480 --fixed --button="Tamam!gtk-ok:0"
}

yad_hata_goster() {
    yad_mesaj dialog-error "Hata" "$1"
}

# Kullanım: yad_bilgi_goster <başlık> <metin>
yad_bilgi_goster() {
    yad_mesaj dialog-information "$1" "$2"
}

# Evet / Hayır sorusu; Evet'e basılırsa 0 döner.
# Kullanım: yad_soru <başlık> <metin>
yad_soru() {
    yad_pencere "$1" --image=dialog-question --text="$(yad_kacis <<< "$2")" --text-align=left \
        --width=440 --fixed --button="Hayır!gtk-no:1" --button="Evet!gtk-yes:0"
}

# Son işlem hata verdiyse hata penceresini gösterip 0 döner (çağıran ekranı bitirir).
yad_hata_varsa_goster() {
    if arayuz_hata_var_mi; then
        yad_hata_goster "$(arayuz_hata_metni)"
        return 0
    fi
    return 1
}

# Son işlemin uyarılarını (stderr'deki UYARI satırları) pencere başlığına eklenecek
# italik metin olarak yazar; uyarı yoksa boş.
yad_uyari_metni() {
    local uyarilar
    uyarilar="$(grep '^UYARI: ' "$ARAYUZ_HATA" 2>/dev/null | sed 's/^UYARI: //')"
    [[ -n "$uyarilar" ]] || return 0
    printf '\n<span foreground="%s"><i>%s</i></span>' "$RENK_TURUNCU" "$(yad_kacis <<< "$uyarilar")"
}

# Bir işlemi arka planda çalıştırırken hareketli bir bekleme çubuğu gösterir.
# Yalnızca İptal edilirse 1 döner (işlem süreç ağacıyla durdurulur). Sonuç ve hatalar
# ARAYUZ_CIKTI / ARAYUZ_HATA dosyalarından okunur.
# Kullanım: yad_bekleyerek_calistir <mesaj> <fonksiyon> [argüman...]
yad_bekleyerek_calistir() {
    local mesaj="$1" pid
    shift

    arayuz_calistir "$@" &
    pid=$!

    {
        while kill -0 "$pid" 2>/dev/null; do
            echo "# $mesaj"
            sleep 0.5
        done
        echo 100
    } | yad_pencere "Lütfen bekleyin" --progress --pulsate --auto-close --width=460 \
            --text="$(yad_kacis <<< "$mesaj")" --button="İptal!gtk-cancel:1"

    if (( PIPESTATUS[1] != 0 )); then
        arayuz_islemi_durdur "$pid"
        log_yaz "BILGI" "GUI: işlem kullanıcı tarafından iptal edildi"
        return 1
    fi
    wait "$pid"
    return 0
}

# --- Ağ bilgileri --------------------------------------------------------------

# Ağ bilgilerini "bilgi<satır>değer" çiftleri olarak yazar (yad listesi her alanı ayrı
# satırda okur).
yad_ag_satirlari() {
    local arayuz adres dns
    local bulundu=0

    while read -r arayuz adres; do
        [[ -n "$arayuz" ]] || continue
        printf '%s\n%s\n' "Arayüz: $arayuz" "$adres"
        bulundu=1
    done < <(ip_adresleri)
    [[ $bulundu -eq 1 ]] || printf '%s\n%s\n' "Arayüz" "IPv4 adresi atanmış arayüz yok"

    read -r adres arayuz < <(ag_gecidi)
    if [[ -n "$adres" ]]; then
        printf '%s\n%s\n' "Varsayılan ağ geçidi" "$adres ($arayuz)"
    else
        printf '%s\n%s\n' "Varsayılan ağ geçidi" "tanımlı değil"
    fi

    dns="$(dns_sunuculari)"
    if [[ -z "$dns" ]]; then
        printf '%s\n%s\n' "DNS sunucusu" "tanımlı değil"
    fi
    while read -r adres; do
        [[ -n "$adres" ]] && printf '%s\n%s\n' "DNS sunucusu" "$adres"
    done <<< "$dns"
}

yad_ag_bilgisi() {
    arayuz_calistir yad_ag_satirlari
    yad_hata_varsa_goster && return 1
    log_yaz "BILGI" "Ağ bilgileri görüntülendi"

    yad_pencere "Ağ Bilgileri" --list --image=network-wired --width=560 --height=320 \
        --text="<b>Bu bilgisayarın ağ ayarları</b>$(yad_uyari_metni)" \
        --column="Bilgi" --column="Değer" --no-click --search-column=0 \
        --button="Kapat!window-close:1" < "$ARAYUZ_CIKTI" > /dev/null
}

# --- İnternet sorunu tanılama sihirbazı ----------------------------------------

# Sihirbazın ham çıktısını (no<TAB>başlık<TAB>sonuç<TAB>ayrıntı) tablo satırlarına çevirir.
yad_sihirbaz_satirlari() {
    local no baslik sonuc ayrinti renk etiket
    while IFS=$'\t' read -r no baslik sonuc ayrinti; do
        [[ "$no" =~ ^[0-9]+$ ]] || continue
        case "$sonuc" in
            BASARILI)  renk="$RENK_YESIL";   etiket="✔ Başarılı" ;;
            BASARISIZ) renk="$RENK_KIRMIZI"; etiket="✘ Başarısız" ;;
            *)         renk="$RENK_GRI";     etiket="– Atlandı" ;;
        esac
        printf '%s\n' "$renk" "$etiket" "$no" "$baslik" "$ayrinti"
    done
}

# İnternet sihirbazını, hangi adımda olduğunu gösteren bir ilerleme çubuğuyla çalıştırır;
# sonucu adım adım renkli bir tabloda, teşhisi tablonun üstünde gösterir.
yad_sihirbaz() {
    local ham="$ARAYUZ_GECICI/sihirbaz.txt"
    local toplam=${#SIHIRBAZ_ADIMLARI[@]} pid biten sonraki teshis baslik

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
    } | yad_pencere "İnternet Sorunu Tanılama" --progress --auto-close --percentage=0 --width=480 \
            --image=system-search --text="İnternet bağlantısı adım adım kontrol ediliyor..." \
            --button="İptal!gtk-cancel:1"

    if (( PIPESTATUS[1] != 0 )); then
        arayuz_islemi_durdur "$pid"
        log_yaz "BILGI" "GUI: sihirbaz kullanıcı tarafından iptal edildi"
        return 1
    fi
    wait "$pid"
    yad_hata_varsa_goster && return 1

    # Teşhis: sihirbaz ilk başarısız adımı "TESHIS<TAB>adım" satırıyla bildirir
    teshis="$(awk -F'\t' '$1 == "TESHIS" { print $2 }' "$ham")"
    if [[ -z "$teshis" ]]; then
        baslik="<span foreground=\"$RENK_YESIL\"><big><b>✔ İnternet bağlantısı çalışıyor.</b></big></span>"
    else
        baslik="<span foreground=\"$RENK_KIRMIZI\"><big><b>✘ Sorun: ${SIHIRBAZ_BASLIK[$teshis]}</b></big></span>"
        baslik+=$'\n'"$(yad_kacis <<< "${SIHIRBAZ_ONERI[$teshis]}")"
    fi

    yad_sihirbaz_satirlari < "$ham" \
        | yad_pencere "İnternet Sorunu Tanılama" --list --image=system-search \
            --width=820 --height=420 --text="$baslik" --no-click --search-column=0 \
            --column=@fore@ --column="Durum" --column="No" --column="Adım" --column="Ayrıntı" \
            --button="Tekrar dene!view-refresh:3" --button="Kapat!window-close:1" > /dev/null
    # Tekrar dene: sihirbazı baştan çalıştırır
    [[ ${PIPESTATUS[1]} -eq 3 ]] && yad_sihirbaz
    return 0
}

# --- Sunucu kontrolü -------------------------------------------------------------

# Kontrol sonuçlarından (ad<TAB>adres<TAB>kontrol<TAB>sonuç<TAB>ayrıntı) sunucu başına
# bir özet satırı çıkarır: renk, durum, ad, adres, ortalama gecikme, eşiğe oranı (0-100,
# çubuk olarak gösterilir), sorunlu kontroller.
# LC_ALL=C: gecikme ondalık sayısı Türkçe locale'de virgülle okunmasın.
yad_sunucu_ozet_satirlari() {
    LC_ALL=C awk -F'\t' -v esik="$YAVAS_ESIK" \
        -v yesil="$RENK_YESIL" -v kirmizi="$RENK_KIRMIZI" -v turuncu="$RENK_TURUNCU" '
        !($1 in durum) { sira[++adet] = $1; adres[$1] = $2; durum[$1] = "BASARILI" }
        $4 == "BASARISIZ" {
            durum[$1] = "BASARISIZ"
            sorun[$1] = (sorun[$1] == "" ? $3 : sorun[$1] ", " $3)
        }
        $4 == "YAVAS" && durum[$1] != "BASARISIZ" { durum[$1] = "YAVAS" }
        # Web kontrolü uyarısı (yavaş yanıt, bitmek üzere olan sertifika); kontrol adı sütunda görünür
        $4 == "UYARI" {
            if (durum[$1] == "BASARILI") durum[$1] = "UYARI"
            sorun[$1] = (sorun[$1] == "" ? $3 : sorun[$1] ", " $3)
        }
        # "min/ort/maks 21.9/24.7/28.3 ms" -> 2. sayı ortalama
        $3 == "PING" && match($5, /[0-9.]+\/[0-9.]+\/[0-9.]+/) {
            split(substr($5, RSTART, RLENGTH), g, "/")
            ort[$1] = g[2]
        }
        END {
            for (i = 1; i <= adet; i++) {
                ad = sira[i]
                if (durum[ad] == "BASARISIZ")  { renk = kirmizi; metin = "✘ Sorunlu" }
                else if (durum[ad] == "YAVAS") { renk = turuncu; metin = "⚠ Yavaş" }
                else if (durum[ad] == "UYARI") { renk = turuncu; metin = "⚠ Uyarı" }
                else                           { renk = yesil;   metin = "✔ Erişilebilir" }
                oran = (ort[ad] == "" ? 0 : int(ort[ad] * 100 / esik))
                if (oran > 100) oran = 100
                print renk; print metin; print ad; print adres[ad]
                print (ort[ad] == "" ? "—" : ort[ad] " ms")
                print oran
                print (sorun[ad] == "" ? "—" : sorun[ad])
            }
        }'
}

# Kontrol sonuçlarını kontrol başına renkli tablo satırlarına çevirir.
yad_sunucu_ayrinti_satirlari() {
    local ad adres kontrol sonuc ayrinti renk etiket
    while IFS=$'\t' read -r ad adres kontrol sonuc ayrinti; do
        case "$sonuc" in
            BASARILI)  renk="$RENK_YESIL";   etiket="✔ Başarılı" ;;
            YAVAS)     renk="$RENK_TURUNCU"; etiket="⚠ Yavaş" ;;
            UYARI)     renk="$RENK_TURUNCU"; etiket="⚠ Uyarı" ;;
            BASARISIZ) renk="$RENK_KIRMIZI"; etiket="✘ Başarısız" ;;
            *)         renk="$RENK_GRI";     etiket="– Atlandı" ;;
        esac
        printf '%s\n' "$renk" "$etiket" "$ad" "$adres" "$kontrol" "$ayrinti"
    done
}

# Kontrol sonuçlarını önce sunucu başına özet tablosunda gösterir; "Ayrıntılar" düğmesi
# her kontrolün ayrı satırda olduğu tabloyu açar.
# Kullanım: yad_kontrol_sonucu_goster <ham sonuç dosyası> <başlık>
yad_kontrol_sonucu_goster() {
    local ham="$1" baslik="$2" sayilar ozet kod toplam sorunlu yavas uyari

    # Sunucu sayıları: toplam, sorunlu, yavaş, uyarılı
    sayilar="$(yad_sunucu_ozet_satirlari < "$ham" \
               | awk 'NR % 7 == 2 { t++; if ($0 ~ /Sorunlu/) s++; if ($0 ~ /Yavaş/) y++; if ($0 ~ /Uyarı/) u++ }
                      END { print t + 0, s + 0, y + 0, u + 0 }')"
    read -r toplam sorunlu yavas uyari <<< "$sayilar"
    if (( sorunlu == 0 && toplam == 1 )); then
        ozet="<span foreground=\"$RENK_YESIL\"><big><b>✔ Sunucuya erişilebiliyor.</b></big></span>"
    elif (( sorunlu == 0 )); then
        ozet="<span foreground=\"$RENK_YESIL\"><big><b>✔ $toplam sunucunun hepsine erişilebiliyor.</b></big></span>"
    else
        ozet="<span foreground=\"$RENK_KIRMIZI\"><big><b>✘ $toplam sunucudan $sorunlu tanesinde sorun var.</b></big></span>"
    fi
    (( yavas > 0 )) && ozet+=$'\n'"<span foreground=\"$RENK_TURUNCU\">⚠ $yavas sunucu yavaş (ortalama gecikme $YAVAS_ESIK ms eşiğini aşıyor).</span>"
    (( uyari > 0 )) && ozet+=$'\n'"<span foreground=\"$RENK_TURUNCU\">⚠ $uyari sunucuda uyarı var (ping engelli, web yanıtı $HTTP_ESIK ms'den yavaş ya da sertifikanın bitmesine $SERTIFIKA_GUN günden az kalmış).</span>"
    ozet+=$'\n'"<small>Gecikme çubuğu, ortalama gecikmenin yavaşlık eşiğine oranıdır.</small>$(yad_uyari_metni)"

    while true; do
        yad_sunucu_ozet_satirlari < "$ham" \
            | yad_pencere "$baslik" --list --image=network-server --width=900 --height=420 \
                --text="$ozet" --search-column=3 \
                --column=@fore@ --column="Durum" --column="Sunucu" --column="Adres" \
                --column="Ort. gecikme" --column="Eşiğe göre:BAR" --column="Sorun ve uyarılar" \
                --button="Ayrıntılar!view-list-symbolic:3" --button="Kapat!window-close:1" > /dev/null
        kod=${PIPESTATUS[1]}
        [[ $kod -eq 3 ]] || return 0

        yad_sunucu_ayrinti_satirlari < "$ham" \
            | yad_pencere "$baslik - Ayrıntılar" --list --image=network-server --width=900 --height=480 \
                --text="<b>Her kontrolün sonucu</b>" --search-column=3 \
                --column=@fore@ --column="Durum" --column="Sunucu" --column="Adres" \
                --column="Kontrol" --column="Ayrıntı" \
                --button="Özete dön!go-previous:1" > /dev/null
    done
}

# Sunucu listesini, kaç sunucunun bittiğini gösteren bir ilerleme çubuğuyla kontrol eder.
yad_liste_kontrol() {
    local dosya="$1" ham="$ARAYUZ_GECICI/ham.txt"
    local toplam pid baslayan son

    # Yorum ve boş olmayan satırlar: kontrol edilecek sunucu sayısının üst sınırı
    toplam="$(grep -cvE '^[[:space:]]*(#|$)' "$dosya" 2>/dev/null)"
    (( toplam > 0 )) || toplam=1

    ( sunucu_listesi_kontrol "$dosya" ) > "$ham" 2> "$ARAYUZ_HATA" &
    pid=$!

    {
        while kill -0 "$pid" 2>/dev/null; do
            baslayan="$(cut -f1 "$ham" | uniq | wc -l)"
            son="$(tail -n 1 "$ham" | cut -f1)"
            echo $(( (baslayan > 0 ? baslayan - 1 : 0) * 100 / toplam ))
            echo "# Kontrol ediliyor: ${son:-ilk sunucu} ($baslayan/$toplam)"
            sleep 0.3
        done
        echo 100
    } | yad_pencere "Sunucu Kontrolü" --progress --auto-close --percentage=0 --width=480 \
            --image=network-server --text="Sunucular kontrol ediliyor: $(basename "$dosya" | yad_kacis)" \
            --button="İptal!gtk-cancel:1"

    if (( PIPESTATUS[1] != 0 )); then
        arayuz_islemi_durdur "$pid"
        log_yaz "BILGI" "GUI: sunucu kontrolü kullanıcı tarafından iptal edildi"
        return 1
    fi
    wait "$pid"
    yad_hata_varsa_goster && return 1

    yad_kontrol_sonucu_goster "$ham" "Sunucu Kontrolü: $(basename "$dosya")"
}

# Tek bir sunucuyu kontrol eder. Girdiler CLI'deki liste satırlarıyla aynı fonksiyonlarla
# doğrulanır.
# Kullanım: yad_tek_sunucu <adres> <port metni>
yad_tek_sunucu() {
    local adres="${1// /}" port_metni="$2"

    if ! hedef_gecerli_mi "$adres"; then
        yad_hata_goster "Geçersiz adres: '$adres'

IPv4 adresi (ör. 8.8.8.8), alan adı (ör. pardus.org.tr) ya da web adresi (ör. https://pardus.org.tr/) girin."
        log_yaz "UYARI" "GUI: geçersiz adres girildi: '$adres'"
        return 1
    fi
    if ! port_metnini_coz "$port_metni"; then
        yad_hata_goster "Geçersiz port: '$ARAYUZ_HATALI_PORT'

Port 1 ile 65535 arasında bir sayı olmalı."
        return 1
    fi

    yad_bekleyerek_calistir "$adres kontrol ediliyor..." hedef_kontrol "elle-girilen" "$adres" "${ARAYUZ_PORTLAR[@]}" \
        || return 0
    yad_hata_varsa_goster && return 1
    yad_kontrol_sonucu_goster "$ARAYUZ_CIKTI" "Sunucu Kontrolü: $adres"
}

# Ne kontrol edileceğini tek bir formdan seçtirir: bir liste dosyası ya da tek sunucu.
yad_sunucu_kontrolu() {
    local girdi secim dosya adres port_metni

    girdi="$(yad_pencere "Sunucu Kontrolü" --form --image=network-server --width=560 \
        --text="<b>Ping, isim çözümleme (DNS), port ve web kontrolü</b>
Bir liste dosyasını ya da tek bir sunucuyu kontrol edebilirsiniz.
Web adresi yazılırsa (ör. https://pardus.org.tr/) HTTP yanıtı ve SSL sertifikası da denetlenir." \
        --separator="|" \
        --field="Kontrol edilecek:CB" "^Liste dosyasındaki sunucular!Tek sunucu" \
        --field="Liste dosyası:FL" "$SUNUCU_LISTESI" \
        --field="Tek sunucu adresi ya da web adresi" "" \
        --field="Tek sunucu portları (virgülle, isteğe bağlı)" "" \
        --button="Vazgeç!gtk-cancel:1" --button="Kontrol et!system-search:0")" || return 0

    # Ayırıcı boşluk olmayan bir karakter: sekme olsaydı read boş alanları atlayıp
    # sonraki alanın değerini kaydırırdı
    IFS='|' read -r secim dosya adres port_metni _ <<< "$girdi"
    if [[ "$secim" == "Tek sunucu" ]]; then
        yad_tek_sunucu "$adres" "$port_metni"
    else
        yad_liste_kontrol "${dosya:-$SUNUCU_LISTESI}"
    fi
}

# --- Dinlenen portlar ------------------------------------------------------------

# dinlenen_portlar_durumlu çıktısını renkli tablo satırlarına çevirir.
yad_port_satirlari() {
    local durum protokol port adres program renk etiket
    while read -r durum protokol port adres program; do
        case "$durum" in
            IZINLI)      renk="$RENK_YESIL";   etiket="✔ İzinli" ;;
            YEREL)       renk="$RENK_GRI";     etiket="Yalnızca yerel" ;;
            GECICI)      renk="$RENK_GRI";     etiket="Geçici (UDP)" ;;
            BEKLENMEYEN) renk="$RENK_KIRMIZI"; etiket="⚠ Beklenmeyen" ;;
            *)           renk="";              etiket="—" ;;
        esac
        printf '%s\n' "$renk" "$etiket" "$protokol" "$port" "$adres" "$program"
    done
}

yad_portlar() {
    local metin beklenmeyen

    arayuz_calistir dinlenen_portlar_durumlu
    yad_hata_varsa_goster && return 1
    log_yaz "BILGI" "Dinlenen portlar listelendi ($(wc -l < "$ARAYUZ_CIKTI") satır)"

    beklenmeyen="$(awk '$1 == "BEKLENMEYEN" { printf "%s%s/%s", (n++ ? ", " : ""), $3, $2 }' "$ARAYUZ_CIKTI")"
    if [[ -z "$IZINLI_PORTLAR" ]]; then
        metin="<b>Dinlenen portlar</b>
<small>İzinli port kontrolü kapalı (agtani.conf → IZINLI_PORTLAR).</small>"
    elif [[ -z "$beklenmeyen" ]]; then
        metin="<span foreground=\"$RENK_YESIL\"><big><b>✔ Beklenmeyen port yok.</b></big></span>
<small>İzinli portlar: $IZINLI_PORTLAR</small>"
    else
        metin="<span foreground=\"$RENK_KIRMIZI\"><big><b>⚠ Dışarıya açık beklenmeyen port: $beklenmeyen</b></big></span>
<small>İzinli portlar: $IZINLI_PORTLAR (agtani.conf → IZINLI_PORTLAR)</small>"
        log_yaz "UYARI" "Beklenmeyen dinlenen port: $beklenmeyen"
    fi
    if ! root_mu; then
        metin+=$'\n'"<span foreground=\"$RENK_TURUNCU\"><i>Root olmadan başka kullanıcılara ait programların adları görünmez (sudo ile açın).</i></span>"
    fi

    yad_port_satirlari < "$ARAYUZ_CIKTI" \
        | yad_pencere "Dinlenen Portlar" --list --image=network-wired --width=760 --height=440 \
            --text="$metin" --search-column=4 \
            --column=@fore@ --column="Durum" --column="Protokol" --column="Port:NUM" \
            --column="Adres" --column="Program" \
            --button="Kapat!window-close:1" > /dev/null
}

# --- Rapor -------------------------------------------------------------------------

yad_rapor() {
    local rapor_dosyasi gosterilecek="$ARAYUZ_GECICI/rapor.txt" ozet

    yad_bekleyerek_calistir "Rapor hazırlanıyor: ağ bilgileri toplanıyor ve sunucular kontrol ediliyor..." \
        rapor_olustur || return 0
    yad_hata_varsa_goster && return 1

    # rapor_olustur stdout'a yalnızca dosyanın yolunu yazar
    rapor_dosyasi="$(head -n 1 "$ARAYUZ_CIKTI")"
    rapor_ekran_metni "$rapor_dosyasi" > "$gosterilecek"
    ozet="$(grep -m1 '^Özet:' "$rapor_dosyasi" 2>/dev/null)"

    yad_pencere "Rapor" --text-info --filename="$gosterilecek" --fontname="$YAD_YAZI_TIPI" \
        --image=x-office-document --width=900 --height=600 \
        --text="<b>Rapor kaydedildi:</b> $(yad_kacis <<< "$rapor_dosyasi")
$(yad_kacis <<< "$ozet")" \
        --button="Raporlar klasörünü aç!folder-open:xdg-open $(printf '%q' "$RAPOR_DIZINI")" \
        --button="Kapat!window-close:1" > /dev/null
}

# --- Zamanlama (cron) --------------------------------------------------------------

# Cron görevinin durumunu, aralığını değiştirmeyi ve kaldırmayı tek pencerede toplar.
# Dakika sayı alanıyla seçilir (1-59); cron_ekle yine de kendi doğrulamasını yapar.
yad_zamanlama() {
    local mevcut durum metin girdi dakika kod

    while true; do
        mevcut="$(cron_satiri | sed -nE 's|^\*/([0-9]+) .*|\1|p')"
        if [[ -n "$mevcut" ]]; then
            durum="<span foreground=\"$RENK_YESIL\"><big><b>✔ Rapor her $mevcut dakikada bir otomatik oluşturuluyor.</b></big></span>"
        else
            durum="<span foreground=\"$RENK_GRI\"><big><b>Otomatik rapor kapalı.</b></big></span>"
        fi
        metin="$durum
Görev crontab'a eklenir; crontab'daki diğer görevlerinize dokunulmaz.
Rapor bir öncekine göre değişirse masaüstü bildirimi gösterilir (BILDIRIM=$BILDIRIM)."

        girdi="$(yad_pencere "Zamanlama" --form --image=alarm --width=560 --text="$metin" \
            --field="Rapor aralığı (dakika):NUM" "${mevcut:-30}!1..59!1" \
            --button="Görevi kaldır!edit-delete:3" --button="Kapat!window-close:1" \
            --button="Kaydet!document-save:0")"
        kod=$?

        case "$kod" in
            0)
                # NUM alanı ondalıklı yazabilir (ör. "30,000000|"): tam sayı kısmı alınır
                dakika="${girdi%%[|.,]*}"
                arayuz_calistir cron_ekle "$dakika"
                yad_hata_varsa_goster || yad_bilgi_goster "Zamanlama" "$(cat "$ARAYUZ_CIKTI")"
                ;;
            3)
                if [[ -z "$mevcut" ]]; then
                    yad_bilgi_goster "Zamanlama" "Rapor görevi cron'da tanımlı değil, kaldırılacak bir şey yok."
                elif yad_soru "Zamanlama" "Rapor görevi cron'dan kaldırılsın mı?
Crontab'daki diğer görevlerinize dokunulmaz."; then
                    arayuz_calistir cron_kaldir
                    yad_hata_varsa_goster || yad_bilgi_goster "Zamanlama" "$(cat "$ARAYUZ_CIKTI")"
                fi
                ;;
            *)  return 0 ;;
        esac
    done
}

# --- Ayarlar -------------------------------------------------------------------------

yad_ayarlar() {
    local anahtar ayar_dosyasi="${AGTANI_AYAR:-$PROJE_DIZINI/agtani.conf}"

    for anahtar in "${AYAR_ANAHTARLARI[@]}"; do
        printf '%s\n' "$anahtar" "${!anahtar:-(boş)}" "${AYAR_ACIKLAMASI[$anahtar]:-}"
    done | yad_pencere "Ayarlar" --list --image=preferences-system --width=900 --height=380 \
        --text="<b>Geçerli ayarlar</b>
<small>Ayar dosyası: $(yad_kacis <<< "$ayar_dosyasi")
Her ayar AGTANI_&lt;AYAR&gt; ortam değişkeniyle ezilebilir.</small>" \
        --column="Ayar" --column="Değer" --column="Açıklama" --no-click \
        --button="Ayar dosyasını aç!accessories-text-editor:xdg-open $(printf '%q' "$ayar_dosyasi")" \
        --button="Kapat!window-close:1" > /dev/null
}

# --- Erişim geçmişi ------------------------------------------------------------------

# gecmis_verisi çıktısını renkli tablo satırlarına çevirir: kesintisiz yeşil, geçmişte
# kesinti olmuş turuncu, kesintisi hâlâ süren kırmızı. Erişilebilirlik çubukla gösterilir.
yad_gecmis_satirlari() {
    local ad adres yuzde olcum ort sayi bas bit sure renk
    while IFS=$'\t' read -r ad adres yuzde olcum ort sayi bas bit sure; do
        # Geçmiş boşken gelen tek boş satır tabloya eklenmesin
        [[ -n "$ad" ]] || continue
        if [[ "$bit" == "sürüyor" ]]; then renk="$RENK_KIRMIZI"
        elif (( sayi > 0 )); then renk="$RENK_TURUNCU"
        else renk="$RENK_YESIL"
        fi
        [[ "$ort" != "-" ]] && ort+=" ms"
        # BAR sütunu tam sayı ister: 97.9 -> 97
        printf '%s\n' "$renk" "$ad" "$adres" "${yuzde%.*}" "%$yuzde" "$olcum" "$ort" "$sayi" \
            "$(kesinti_metni "$bas" "$bit" "$sure")"
    done
}

# Erişim geçmişi tablosu; düğmelerle süre değiştirilir (24 saat / 7 gün / 30 gün).
yad_gecmis() {
    local gun=7 veri kod metin

    while true; do
        veri="$(gecmis_verisi "$gun")"
        if [[ -z "$veri" ]]; then
            metin="<b>Son $gun günde kayıtlı ölçüm yok.</b>
Geçmiş, her rapor üretildiğinde dolar. Zamanlama ekranından otomatik rapor ekleyebilirsiniz."
        else
            metin="<b>Erişim geçmişi: son $gun gün</b>
<small>Erişim: sorunsuz ölçümlerin oranı · Kesinti: art arda başarısız ölçüm dizisi sayısı
Dosya: $(yad_kacis <<< "$GECMIS_DOSYASI")</small>"
        fi

        yad_gecmis_satirlari <<< "$veri" \
            | yad_pencere "Erişim Geçmişi" --list --image=x-office-spreadsheet --width=900 --height=420 \
                --text="$metin" --no-click \
                --column=@fore@ --column="Sunucu" --column="Adres" --column="Erişim:BAR" --column="Oran" \
                --column="Ölçüm:NUM" --column="Ort. ping" --column="Kesinti:NUM" --column="Son kesinti" \
                --button="24 saat:2" --button="7 gün:3" \
                --button="30 gün:4" --button="Kapat!window-close:1" > /dev/null
        kod=${PIPESTATUS[1]}
        case "$kod" in
            2) gun=1 ;;
            3) gun=7 ;;
            4) gun=30 ;;
            *) break ;;
        esac
    done
    log_yaz "BILGI" "GUI: erişim geçmişi görüntülendi"
}

# --- Ana panel -----------------------------------------------------------------------

# Panelin üstündeki durum özeti: IP, ağ geçidi, internet bağlantısı ve otomatik rapor.
# İnternet hızlıca (tek ping, olmazsa TCP 443) denenir ki panel beklemeden açılsın.
yad_durum_metni() {
    local arayuz adres gecit internet zamanlama dakika dis="${SIHIRBAZ_DIS_ADRESLER[0]}"

    read -r arayuz adres < <(ip_adresleri)
    read -r gecit _ < <(ag_gecidi)

    if ping -c 1 -W 1 "$dis" >/dev/null 2>&1 || nc -z -w 1 "$dis" 443 >/dev/null 2>&1; then
        internet="<span foreground=\"$RENK_YESIL\"><b>✔ bağlı</b></span>"
    else
        internet="<span foreground=\"$RENK_KIRMIZI\"><b>✘ bağlantı yok</b></span>"
    fi
    dakika="$(cron_satiri | sed -nE 's|^\*/([0-9]+) .*|\1|p')"
    zamanlama="${dakika:+her $dakika dakikada bir}"

    printf '%s\n' "<span size=\"x-large\"><b>$YAD_BASLIK</b></span>" \
        "<small>Sürüm $SURUM · Pardus için Bash ile yazılmış ağ tanılama aracı</small>" "" \
        "IP adresi: <b>${adres:-yok}</b>${arayuz:+ ($arayuz)}      Ağ geçidi: <b>${gecit:-yok}</b>" \
        "İnternet: $internet      Otomatik rapor: <b>${zamanlama:-kapalı}</b>"
}

# Panelin simgeleri: her öğe için ad, ipucu, simge ve ekran adı (yad --icons --listen biçimi).
# Simge görünümü pencere büyüdükçe genişler ve simgeleri yeniden dizer.
yad_panel_ogeleri() {
    local komut="$1" ad ipucu simge ekran
    while IFS='|' read -r ad ipucu simge ekran; do
        printf '%s\n' "$ad" "$ipucu" "$simge" "$komut $ekran" "FALSE"
    done <<'OGELER'
Ağ bilgileri|IP adresi, ağ geçidi ve DNS sunucuları|network-wired|ag
İnternet sihirbazı|İnternet neden çalışmıyor? Adım adım bulur|system-search|sihirbaz
Sunucu kontrolü|Ping, isim çözümleme ve port kontrolü|network-server|sunucu
Dinlenen portlar|Açık portlar ve programlar, izin dışı port uyarısı|network-workgroup|portlar
Rapor oluştur|Tarihli rapor; önceki raporla karşılaştırma|x-office-document|rapor
Erişim geçmişi|Erişilebilirlik yüzdesi ve kesintiler|x-office-spreadsheet|gecmis
Zamanlama|Cron ile otomatik rapor|alarm|zamanlama
Ayarlar|Geçerli ayarlar ve ayar dosyası|preferences-system|ayarlar
OGELER
}

yad_ana_panel() {
    local komut kod
    # Simgeler ekranları ayrı süreçte açar; panel açık kalır
    komut="$(printf '%q' "$PROJE_DIZINI/agtani.sh") --gui-ekran"

    while true; do
        yad_panel_ogeleri "$komut" \
            | yad_pencere "Ana Panel" --icons --listen --single-click --item-width=130 \
                --width=720 --height=460 --image="$YAD_SIMGE" --text="$(yad_durum_metni)" \
                --button="Durumu yenile!view-refresh:3" --button="Kapat!window-close:1" > /dev/null
        kod=${PIPESTATUS[1]}
        # Yenile: durum özeti yeniden hesaplanıp panel tekrar açılır
        [[ $kod -eq 3 ]] || break
    done
}

# --- Başlatma ------------------------------------------------------------------------

# Grafik oturum var mı? (yad X11 ya da Wayland ister)
yad_oturum_kontrol() {
    if [[ -z "${DISPLAY:-}" && -z "${WAYLAND_DISPLAY:-}" ]]; then
        hata_ver "Grafik arayüz için masaüstü oturumu bulunamadı (DISPLAY ve WAYLAND_DISPLAY boş). Terminalde: $(basename "$0") --tui" \
            "$KOD_HATALI_GIRDI"
    fi
}

# Ana paneli açar.
yad_baslat() {
    yad_oturum_kontrol
    arayuz_hazirla
    log_yaz "BILGI" "Grafik arayüz (yad) açıldı"
    yad_ana_panel
    log_yaz "BILGI" "Grafik arayüz (yad) kapatıldı"
}

# Panelden bir ekranı açar. Her ekran ayrı bir süreçtir; kendi geçici dizinini kullanır.
# Kullanım: yad_ekran_ac <ag|sihirbaz|sunucu|portlar|rapor|zamanlama|ayarlar>
yad_ekran_ac() {
    yad_oturum_kontrol
    arayuz_hazirla
    case "$1" in
        ag)        yad_ag_bilgisi ;;
        sihirbaz)  yad_sihirbaz ;;
        sunucu)    yad_sunucu_kontrolu ;;
        portlar)   yad_portlar ;;
        rapor)     yad_rapor ;;
        gecmis)    yad_gecmis ;;
        zamanlama) yad_zamanlama ;;
        ayarlar)   yad_ayarlar ;;
        *)
            hata_ver "Bilinmeyen ekran: '$1'. Geçerli ekranlar: ag, sihirbaz, sunucu, portlar, rapor, gecmis, zamanlama, ayarlar" \
                "$KOD_HATALI_GIRDI"
            ;;
    esac
}
