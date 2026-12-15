#!/usr/bin/env bash
#
# Web adresi kontrolleri: web adresini ayrıştırma, HTTP durum kodu ve yanıt süresi (curl),
# SSL sertifikasının geçerliliği ve bitmesine kalan gün (openssl).
# Sonuçlar lib/core.sh'deki sonuç satırı biçimindedir (sonuc_yaz); hedef_kontrol bu dosyadaki
# web_kontrol'ü sunucu kontrolünden sonra çağırır.

# --- Web adresi ------------------------------------------------------------

# Web adresi mi? (http:// ya da https:// ile başlar)
url_mi() {
    [[ "$1" == http://* || "$1" == https://* ]]
}

# Web adresini parçalarına ayırır ve "şema makine port yol" olarak yazar:
#   https://pardus.org.tr/saglik    ->  "https pardus.org.tr 443 /saglik"
#   http://192.168.1.1:8080         ->  "http 192.168.1.1 8080 /"
# Makine geçerli bir IPv4 adresi ya da alan adı değilse, port 1-65535 dışındaysa hata döner.
url_ayristir() {
    local sema makine port yol
    # 1: şema, 2: makine, 4: port (isteğe bağlı), 5: yol ve sorgu (isteğe bağlı)
    [[ "$1" =~ ^(https?)://([^/:?#]+)(:([0-9]{1,5}))?([/?#][^[:space:]]*)?$ ]] || return 1
    sema="${BASH_REMATCH[1]}"
    makine="${BASH_REMATCH[2]}"
    port="${BASH_REMATCH[4]}"
    yol="${BASH_REMATCH[5]:-/}"

    adres_gecerli_mi "$makine" || return 1
    if [[ -z "$port" ]]; then
        if [[ "$sema" == "https" ]]; then port=443; else port=80; fi
    fi
    port_gecerli_mi "$port" || return 1
    echo "$sema $makine $port $yol"
}

# --- HTTP ve SSL kontrolleri -----------------------------------------------

# curl'ün bağlantı hatası çıkış kodunu açıklamaya çevirir.
curl_hata_metni() {
    case "$1" in
        6)  echo "isim çözülemedi" ;;
        7)  echo "bağlantı reddedildi" ;;
        28) echo "zaman aşımı" ;;
        35) echo "SSL bağlantısı kurulamadı" ;;
        60) echo "sertifika doğrulanamadı" ;;
        *)  echo "bağlantı hatası (curl çıkış kodu $1)" ;;
    esac
}

# Web adresine istek gönderir ve "durum_kodu süre_ms [yönlendirme_adresi]" yazar,
# ör. "200 312" ya da "301 85 https://www.ornek.com/".
# Yönlendirmeler izlenmez: 301/302 yanıtı da sunucunun çalıştığını gösterir.
# Bağlantı kurulamazsa curl'ün çıkış kodu döner (bkz. curl_hata_metni).
http_istegi() {
    local cikti kod
    cikti="$(curl -sS -o /dev/null --connect-timeout "$ZAMAN_ASIMI" --max-time "$((ZAMAN_ASIMI * 3))" \
                  -A "pardus-ag-tanilama/$SURUM" -w '%{http_code} %{time_total} %{redirect_url}' \
                  "$1" 2>> "$LOG_DOSYASI")"
    kod=$?
    (( kod == 0 )) || return "$kod"
    # time_total saniye cinsinden ondalık sayıdır (ör. 0.312); milisaniyeye yuvarlanır
    LC_ALL=C awk '{ printf "%s %d %s\n", $1, $2 * 1000 + 0.5, $3 }' <<< "$cikti"
}

# HTTP durum kodunu kısa bir açıklamayla yazar, ör. "404 sayfa bulunamadı".
http_durum_metni() {
    case "$1" in
        2??) echo "$1" ;;
        301|302|303|307|308) echo "$1 yönlendirme" ;;
        401) echo "401 kimlik doğrulama gerekli" ;;
        403) echo "403 erişim yasak" ;;
        404) echo "404 sayfa bulunamadı" ;;
        5??) echo "$1 sunucu hatası" ;;
        *)   echo "$1" ;;
    esac
}

# Sunucunun SSL sertifikasını alır ve doğrular. Çıktı: "bitiş_tarihi kalan_gün doğrulama_kodu",
# ör. "2027-02-09 57 0". Süresi dolmuşsa gün sayısı eksidir. Doğrulama kodu 0 ise sertifika
# güvenilir ve bu makine adına verilmiştir (bkz. sertifika_hata_metni). Alınamazsa hata döner.
# Kullanım: sertifika_bilgisi <makine> <port>
sertifika_bilgisi() {
    local makine="$1" port="$2" cikti bitis bitis_sn fark dogrulama ad_secenegi
    local gun

    # Sertifikanın makine adına (ya da IP adresine) verilip verilmediği de denetlensin
    if ip_gecerli_mi "$makine"; then
        ad_secenegi=(-verify_ip "$makine")
    else
        ad_secenegi=(-servername "$makine" -verify_hostname "$makine")
    fi

    # s_client bağlantı ve doğrulama ayrıntılarını her seferinde stderr'e yazar; bunlar hata
    # değildir, log'u doldurmasın diye atılır. Sertifika ve doğrulama sonucu stdout'tadır.
    cikti="$(timeout "$ZAMAN_ASIMI" openssl s_client -connect "$makine:$port" "${ad_secenegi[@]}" \
                 < /dev/null 2> /dev/null)"

    # "    Verify return code: 18 (self-signed certificate)"
    dogrulama="$(sed -n 's/^ *Verify return code: \([0-9]*\).*/\1/p' <<< "$cikti" | tail -n 1)"
    # "notAfter=Feb  9 13:09:08 2027 GMT"
    bitis="$(openssl x509 -noout -enddate <<< "$cikti" 2>> "$LOG_DOSYASI" | sed -n 's/^notAfter=//p')"
    [[ -n "$bitis" ]] || return 1

    # Ay adı İngilizcedir; date -d Türkçe locale'de de okusun diye C locale'inde çalışır
    bitis_sn="$(LC_ALL=C date -d "$bitis" +%s 2>> "$LOG_DOSYASI")" || return 1
    fark=$(( bitis_sn - $(date +%s) ))
    # Tam gün sayısı; süresi geçmişse aşağı yuvarlanır (12 saat önce dolmuş = -1 gün)
    if (( fark >= 0 )); then
        gun=$(( fark / 86400 ))
    else
        gun=-$(( (-fark + 86399) / 86400 ))
    fi
    echo "$(date -d "@$bitis_sn" +%Y-%m-%d) $gun ${dogrulama:-0}"
}

# openssl doğrulama kodunu açıklamaya çevirir.
sertifika_hata_metni() {
    case "$1" in
        10)       echo "süresi dolmuş" ;;
        18|19)    echo "kendinden imzalı" ;;
        20|21|2)  echo "güvenilir bir yetkili tarafından imzalanmamış ya da zincir eksik" ;;
        62|64)    echo "bu adrese verilmemiş (ad uyuşmuyor)" ;;
        *)        echo "doğrulanamadı (openssl kodu $1)" ;;
    esac
}

# Web adresini kontrol eder: HTTP durum kodu ve yanıt süresi; https ise SSL sertifikasının
# geçerliliği ve kalan gün sayısı. Sonuç satırlarında adres olarak makine adı kullanılır.
# Kullanım: web_kontrol <ad> <url>
web_kontrol() {
    local ad="$1" url="$2"
    local sema makine port yol etiket cikti kod sure yonlendirme ayrinti tarih kalan dogrulama
    local curl_kodu=0 basarisiz_var=0

    read -r sema makine port yol < <(url_ayristir "$url")
    if [[ "$sema" == "https" ]]; then etiket="HTTPS"; else etiket="HTTP"; fi
    # Kök dışındaki yollar ayrıntıda gösterilir: "/saglik: 200, 312 ms"
    local onek=""
    [[ "$yol" != "/" ]] && onek="$yol: "

    # 1) HTTP isteği
    if ! command -v curl > /dev/null 2>&1; then
        sonuc_yaz "$ad" "$makine" "$etiket" "ATLANDI" "curl kurulu değil"
    elif cikti="$(http_istegi "$url")"; then
        read -r kod sure yonlendirme <<< "$cikti"
        ayrinti="$onek$(http_durum_metni "$kod"), $sure ms"
        [[ -n "$yonlendirme" ]] && ayrinti+=" → $yonlendirme"
        case "$kod" in
            [23]??)
                if (( sure > HTTP_ESIK )); then
                    sonuc_yaz "$ad" "$makine" "$etiket" "UYARI" "yavaş yanıt, $ayrinti (eşik $HTTP_ESIK)"
                    log_yaz "UYARI" "$ad ($url): yavaş yanıt, $sure ms > $HTTP_ESIK ms"
                else
                    sonuc_yaz "$ad" "$makine" "$etiket" "BASARILI" "$ayrinti"
                fi
                ;;
            *)
                sonuc_yaz "$ad" "$makine" "$etiket" "BASARISIZ" "$ayrinti"
                log_yaz "UYARI" "$ad ($url): HTTP $kod"
                basarisiz_var=1
                ;;
        esac
    else
        curl_kodu=$?
        sonuc_yaz "$ad" "$makine" "$etiket" "BASARISIZ" "$onek$(curl_hata_metni "$curl_kodu")"
        log_yaz "UYARI" "$ad ($url): $(curl_hata_metni "$curl_kodu")"
        basarisiz_var=1
    fi

    # 2) SSL sertifikası (yalnızca https)
    if [[ "$sema" == "https" ]]; then
        if ! command -v openssl > /dev/null 2>&1; then
            sonuc_yaz "$ad" "$makine" "SSL" "ATLANDI" "openssl kurulu değil"
        elif [[ "$curl_kodu" =~ ^(6|7|28)$ ]]; then
            # Sunucuya hiç bağlanılamadıysa sertifikayı da almak mümkün değil
            sonuc_yaz "$ad" "$makine" "SSL" "ATLANDI" "bağlantı kurulamadı"
        elif ! read -r tarih kalan dogrulama < <(sertifika_bilgisi "$makine" "$port") || [[ -z "$kalan" ]]; then
            sonuc_yaz "$ad" "$makine" "SSL" "BASARISIZ" "sertifika alınamadı"
            basarisiz_var=1
        elif (( kalan < 0 )); then
            sonuc_yaz "$ad" "$makine" "SSL" "BASARISIZ" "süresi dolmuş (bitiş $tarih)"
            log_yaz "UYARI" "$ad ($makine): SSL sertifikasının süresi $tarih tarihinde dolmuş"
            basarisiz_var=1
        elif (( dogrulama != 0 )); then
            # Süresi geçerli ama güvenilmiyor (kendinden imzalı, ad uyuşmuyor...)
            sonuc_yaz "$ad" "$makine" "SSL" "BASARISIZ" "$(sertifika_hata_metni "$dogrulama"), bitiş $tarih"
            log_yaz "UYARI" "$ad ($makine): SSL sertifikası doğrulanamadı: $(sertifika_hata_metni "$dogrulama")"
            basarisiz_var=1
        elif (( kalan < SERTIFIKA_GUN )); then
            sonuc_yaz "$ad" "$makine" "SSL" "UYARI" "$kalan gün kaldı (bitiş $tarih, eşik $SERTIFIKA_GUN gün)"
            log_yaz "UYARI" "$ad ($makine): SSL sertifikasının bitmesine $kalan gün kaldı"
        else
            sonuc_yaz "$ad" "$makine" "SSL" "BASARILI" "geçerli, $kalan gün kaldı (bitiş $tarih)"
        fi
    fi

    return "$basarisiz_var"
}
