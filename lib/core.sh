#!/usr/bin/env bash
#
# Çekirdek ağ işlevleri: girdi doğrulama, ağ bilgileri, sunucu ve port kontrolleri.
# Bu fonksiyonlar arayüz bilmez; sonucu stdout'a yazar ya da çıkış koduyla bildirir.
# CLI, TUI ve GUI kipleri aynı fonksiyonları çağırır.

# --- Girdi doğrulama -------------------------------------------------------

# IPv4 adresi mi? Her bölüm 0-255 arasında olmalı.
# Baştaki sıfır kabul edilmez: ping "010" yazılan bölümü sekizlik sayı (8) olarak okur.
ip_gecerli_mi() {
    local parca
    [[ "$1" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]] || return 1

    # BASH_REMATCH[0] eşleşmenin tamamı, 1-4 parantez içindeki bölümler
    for parca in "${BASH_REMATCH[@]:1}"; do
        [[ "$parca" =~ ^0[0-9] ]] && return 1
        (( 10#$parca <= 255 )) || return 1
    done
}

# Port numarası mı? 1-65535 arası tam sayı.
port_gecerli_mi() {
    [[ "$1" =~ ^[0-9]{1,5}$ ]] && (( 10#$1 >= 1 && 10#$1 <= 65535 ))
}

# Alan adı ya da makine adı mı? (ör. pardus.org.tr, localhost, modem)
# Her etiket harf/rakamla başlar ve biter, arada tire olabilir, en fazla 63 karakter.
#
# Harfler [a-zA-Z] aralığı yerine tek tek yazılır: aralıklar dilin sıralamasına göre
# yorumlanır ve tr_TR.UTF-8'de 'i' ile 'I' bu aralığa girmez (github.com reddedilirdi).
# Açık liste her locale'de aynı sonucu verir. [[:alnum:]] ise ğ, ü, ş gibi harfleri de kabul eder.
ALAN_ADI_KARAKTERLERI='abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'

alan_adi_gecerli_mi() {
    local k="$ALAN_ADI_KARAKTERLERI"
    local etiket="[$k]([$k-]{0,61}[$k])?"

    # Yalnızca rakam ve noktadan oluşuyorsa (ör. 999.1.1.1) alan adı değil, hatalı IP'dir
    [[ "$1" =~ ^[0-9.]+$ ]] && return 1
    [[ ${#1} -le 253 ]] || return 1
    [[ "$1" =~ ^$etiket(\.$etiket)*$ ]]
}

# Sunucu adresi olarak kabul edilir mi? (IPv4 ya da alan adı)
adres_gecerli_mi() {
    ip_gecerli_mi "$1" || alan_adi_gecerli_mi "$1"
}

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

# Kontrol edilecek hedef geçerli mi? (IPv4, alan adı ya da web adresi)
hedef_gecerli_mi() {
    if url_mi "$1"; then
        url_ayristir "$1" > /dev/null
    else
        adres_gecerli_mi "$1"
    fi
}

# --- Ağ bilgileri ----------------------------------------------------------

# Döngü arabirimi (lo) dışındaki arayüzleri ve IPv4 adreslerini yazar.
# Çıktı: her satırda "arayüz adres/önek", ör. "enp0s3 10.0.2.15/24"
ip_adresleri() {
    # ip -o: her adres tek satırda; 2. alan arayüz, 4. alan adres/önek
    ip -4 -o addr show 2>> "$LOG_DOSYASI" | awk '$2 != "lo" { print $2, $4 }'
}

# Varsayılan ağ geçidini yazar. Çıktı: "adres arayüz", ör. "10.0.2.2 enp0s3"
ag_gecidi() {
    ip route show default 2>> "$LOG_DOSYASI" \
        | awk '/^default via/ { for (i = 1; i < NF; i++) if ($i == "dev") print $3, $(i + 1) }'
}

# Kullanılan DNS sunucularını yazar (her satırda bir adres).
# systemd-resolved kullanılıyorsa resolv.conf'ta yalnızca 127.0.0.53 görünür;
# o durumda gerçek sunucular resolvectl'den okunur.
dns_sunuculari() {
    local sunucular
    sunucular="$(grep -E '^[[:space:]]*nameserver[[:space:]]+' /etc/resolv.conf 2>> "$LOG_DOSYASI" \
                 | awk '{ print $2 }')"

    if [[ "$sunucular" == "127.0.0.53" ]] && command -v resolvectl >/dev/null 2>&1; then
        resolvectl dns 2>> "$LOG_DOSYASI" \
            | grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' \
            | sort -u
    else
        printf '%s\n' "$sunucular"
    fi
}

# Ağ bilgilerini okunabilir bir metin olarak yazar. CLI doğrudan basar,
# TUI ve GUI aynı metni pencerede gösterir.
ag_bilgisi_goster() {
    local arayuz adres arayuz_adi
    local adresler gecit dns

    # pipefail açık olduğu için ip komutu hata verirse fonksiyon da hata döner
    if ! adresler="$(ip_adresleri)"; then
        uyari_ver "IP adresleri okunamadı, ayrıntı için: $LOG_DOSYASI"
    fi
    if ! gecit="$(ag_gecidi)"; then
        uyari_ver "Yönlendirme tablosu okunamadı, ayrıntı için: $LOG_DOSYASI"
    fi
    dns="$(dns_sunuculari)"

    echo "Arayüzler ve IPv4 adresleri:"
    if [[ -z "$adresler" ]]; then
        echo "  (IP adresi atanmış arayüz yok)"
        log_yaz "UYARI" "IP adresi atanmış arayüz bulunamadı"
    else
        while read -r arayuz adres; do
            printf '  %-12s %s\n' "$arayuz" "$adres"
        done <<< "$adresler"
    fi

    echo
    echo "Varsayılan ağ geçidi:"
    if [[ -z "$gecit" ]]; then
        echo "  (tanımlı değil, bu makine dış ağa çıkamaz)"
    else
        while read -r adres arayuz_adi; do
            printf '  %-15s (%s)\n' "$adres" "$arayuz_adi"
        done <<< "$gecit"
    fi

    echo
    echo "DNS sunucuları:"
    if [[ -z "$dns" ]]; then
        echo "  (tanımlı değil, alan adları çözülemez)"
    else
        while read -r adres; do
            echo "  $adres"
        done <<< "$dns"
    fi

    log_yaz "BILGI" "Ağ bilgileri görüntülendi"
}

# --- Sunucu kontrolleri ----------------------------------------------------
#
# Kontrol fonksiyonları sonucu sekmeyle ayrılmış tek bir satır olarak yazar:
#   ad <TAB> adres <TAB> kontrol <TAB> sonuç <TAB> ayrıntı
# sonuç: BASARILI, YAVAS, UYARI, BASARISIZ ya da ATLANDI. YAVAS erişilebilir ama ortalama ping
# gecikmesi YAVAS_ESIK'i aşmış demektir. UYARI: HTTP yanıtı HTTP_ESIK'ten yavaş, SSL sertifikasının
# bitmesine SERTIFIKA_GUN'den az kalmış ya da ping yanıtı yok ama TCP bağlantısı kurulabiliyor
# (ping engelli). İkisi de başarısızlık sayılmaz.
# Ekran, rapor ve arayüzler bu satırları
# kendi biçimlerinde gösterir; kontrol kodu tek bir yerde kalır.

# Tek bir sonuç satırı yazar.
sonuc_yaz() {
    printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5"
}

# Adresi DNS ile çözer, ilk IP adresini yazar (IPv4 yoksa IPv6). Çözülemezse hata döner.
# Önce host denenir; çözemezse ve dig kuruluysa bir de dig ile denenir.
isim_coz() {
    local ip
    if ip="$(host -W "$ZAMAN_ASIMI" "$1" 2>> "$LOG_DOSYASI" \
            | awk '/has address/ { print $NF; bulundu = 1; exit }
                   /has IPv6 address/ && !v6 { v6 = $NF }
                   END { if (!bulundu && v6) print v6; exit !(bulundu || v6) }')"; then
        echo "$ip"
        return 0
    fi

    command -v dig >/dev/null 2>&1 || return 1
    # dig +short yanıttaki CNAME adlarını da yazar; yalnızca IP adresi biçimindeki ilk satır alınır
    ip="$( { dig +short +time="$ZAMAN_ASIMI" +tries=1 "$1" A
             dig +short +time="$ZAMAN_ASIMI" +tries=1 "$1" AAAA; } 2>> "$LOG_DOSYASI" \
           | grep -m 1 -E '^[0123456789abcdefABCDEF:.]+$')"
    [[ -n "$ip" ]] || return 1
    log_yaz "UYARI" "$1: host çözemedi, dig ile çözüldü ($ip)"
    echo "$ip"
}

# Adı yalnızca bu makinenin /etc/hosts dosyasında arar (ör. localhost, yerel geliştirme adları).
# host ve dig doğrudan DNS sunucusuna sorduğu için bu adları bulamaz. IPv4 adresi öncelikli.
yerel_ad_coz() {
    { getent -s files ahostsv4 "$1"; getent -s files hosts "$1"; } 2>> "$LOG_DOSYASI" \
        | awk 'NR == 1 { print $1; bulundu = 1 } END { exit !bulundu }'
}

# dig ile adresi sorgular; yanıtı veren DNS sunucusunu, sorgu süresini ve yanıt durumunu
# yazar: "sunucu süre_ms durum", ör. "8.8.8.8 24 NOERROR" ya da "8.8.8.8 48 NXDOMAIN".
# dig kurulu değilse ya da hiçbir DNS sunucusu yanıt vermezse hata döner.
dns_sorgu_bilgisi() {
    command -v dig >/dev/null 2>&1 || return 1
    # ";; ->>HEADER<<- opcode: QUERY, status: NOERROR, id: 995"
    # ";; Query time: 24 msec"
    # ";; SERVER: 8.8.8.8#53(8.8.8.8) (UDP)"
    dig +time="$ZAMAN_ASIMI" +tries=1 "$1" A 2>> "$LOG_DOSYASI" \
        | awk '/status:/          { if (match($0, /status: [A-Z]+/)) durum = substr($0, RSTART + 8, RLENGTH - 8) }
               /^;; Query time:/  { sure = $4 }
               /^;; SERVER:/      { sunucu = $3; sub(/#.*/, "", sunucu) }
               END { if (sunucu == "") exit 1; print sunucu, sure, durum }'
}

# DNS kontrol satırına eklenecek dig bilgisi: " (DNS 8.8.8.8, 24 ms)" ya da hata
# durumunda " (NXDOMAIN, DNS 8.8.8.8)". dig yoksa boş.
dns_ek_bilgisi() {
    local sunucu sure durum
    read -r sunucu sure durum < <(dns_sorgu_bilgisi "$1") || return 0
    [[ -n "$sunucu" ]] || return 0
    if [[ "$2" == "basarili" ]]; then
        echo " (DNS $sunucu, $sure ms)"
    else
        echo " (${durum:-yanıt yok}, DNS $sunucu)"
    fi
}

# Adrese ping atar, başarılıysa gecikme istatistiklerini yazar:
#   "en_düşük ortalama en_yüksek kayıp"   ör. "9.1 9.3 9.6 0"   (ms, bir basamağa yuvarlanmış; kayıp yüzde)
ping_istatistikleri() {
    local cikti
    cikti="$(ping -c "$PING_SAYISI" -W "$ZAMAN_ASIMI" "$1" 2>> "$LOG_DOSYASI")" || return 1
    # "3 packets transmitted, 3 received, 0% packet loss, time 2003ms"
    # "rtt min/avg/max/mdev = 9.1/9.3/9.6/0.2 ms"  ->  '/' ve '=' ile bölününce 5, 6, 7. alanlar
    # LC_ALL=C: Türkçe locale'de ondalık ayırıcı virgüldür; awk "9.3"ü 9 okur ve "9,3" yazar.
    LC_ALL=C awk -F'[/=]' '/packet loss/ { if (match($0, /[0-9.]+% packet loss/)) kayip = substr($0, RSTART, RLENGTH - 13) }
                  /^(rtt|round-trip)/ { gsub(/ /, ""); printf "%.1f %.1f %.1f %s\n", $5, $6, $7, kayip + 0 }' <<< "$cikti"
}

# Adrese ping atar, başarılıysa yalnızca ortalama gecikmeyi (ms) yazar.
ping_at() {
    local en_dusuk ortalama en_yuksek kayip
    read -r en_dusuk ortalama en_yuksek kayip < <(ping_istatistikleri "$1") || return 1
    echo "$ortalama"
}

# Gecikme (ms, ondalıklı olabilir) eşikten büyük mü? Bash ondalık sayı karşılaştıramaz, awk ile yapılır
# (ondalık ayırıcı nokta olsun diye C locale'inde).
# Kullanım: esigi_asiyor_mu <gecikme> <eşik>
esigi_asiyor_mu() {
    LC_ALL=C awk -v g="$1" -v e="$2" 'BEGIN { exit !(g + 0 > e + 0) }'
}

# Adresin verilen TCP portuna bağlanılabiliyor mu?
port_acik_mi() {
    nc -z -w "$ZAMAN_ASIMI" "$1" "$2" 2>> "$LOG_DOSYASI"
}

# Bir sunucuyu DNS, ping ve verilen portlar için kontrol eder.
# Dönüş: 0 hepsi başarılı, 1 bir kontrol başarısız, 2 isim çözülemedi.
# Kullanım: sunucu_kontrol <ad> <adres> [port...]
sunucu_kontrol() {
    local ad="$1" adres="$2"
    shift 2
    local port cozulen en_dusuk ortalama en_yuksek kayip ayrinti
    local basarisiz_var=0

    # 1) İsim çözümleme. IP adresi verilmişse gerek yok. Ad /etc/hosts'ta varsa (ör. localhost)
    #    oradaki adres kullanılır; yoksa DNS'e sorulur.
    if ip_gecerli_mi "$adres"; then
        sonuc_yaz "$ad" "$adres" "DNS" "ATLANDI" "IP adresi verilmiş"
    elif cozulen="$(yerel_ad_coz "$adres")"; then
        sonuc_yaz "$ad" "$adres" "DNS" "BASARILI" "$cozulen (/etc/hosts)"
    elif cozulen="$(isim_coz "$adres")"; then
        sonuc_yaz "$ad" "$adres" "DNS" "BASARILI" "$cozulen$(dns_ek_bilgisi "$adres" basarili)"
    else
        # İsim çözülemezse ping ve port denemenin anlamı yok
        sonuc_yaz "$ad" "$adres" "DNS" "BASARISIZ" "isim çözülemedi$(dns_ek_bilgisi "$adres" basarisiz)"
        sonuc_yaz "$ad" "$adres" "PING" "ATLANDI" "isim çözülemedi"
        for port in "$@"; do
            sonuc_yaz "$ad" "$adres" "PORT $port" "ATLANDI" "isim çözülemedi"
        done
        log_yaz "UYARI" "$ad ($adres): isim çözülemedi"
        # 2: isim çözülemedi (hedef_kontrol bu durumda web kontrolünü de atlar)
        return 2
    fi

    # 2) Erişilebilirlik
    if read -r en_dusuk ortalama en_yuksek kayip < <(ping_istatistikleri "$adres") && [[ -n "$ortalama" ]]; then
        # ping'in kendi gösterimi gibi: en düşük/ortalama/en yüksek
        ayrinti="min/ort/maks $en_dusuk/$ortalama/$en_yuksek ms"
        [[ "${kayip:-0}" != "0" ]] && ayrinti+=", %$kayip kayıp"
        if esigi_asiyor_mu "$ortalama" "$YAVAS_ESIK"; then
            sonuc_yaz "$ad" "$adres" "PING" "YAVAS" "yavaş, $ayrinti (eşik $YAVAS_ESIK)"
            log_yaz "UYARI" "$ad ($adres): yavaş, ortalama $ortalama ms > $YAVAS_ESIK ms"
        else
            sonuc_yaz "$ad" "$adres" "PING" "BASARILI" "$ayrinti"
        fi
    else
        sonuc_yaz "$ad" "$adres" "PING" "BASARISIZ" "yanıt yok"
        basarisiz_var=1
    fi

    # 3) Portlar
    for port in "$@"; do
        if port_acik_mi "$adres" "$port"; then
            sonuc_yaz "$ad" "$adres" "PORT $port" "BASARILI" "açık"
        else
            sonuc_yaz "$ad" "$adres" "PORT $port" "BASARISIZ" "kapalı ya da zaman aşımı"
            basarisiz_var=1
        fi
    done

    log_yaz "BILGI" "$ad ($adres) kontrol edildi"
    # Herhangi bir kontrol başarısızsa 1 döner (cron ve rapor bunu kullanır)
    return "$basarisiz_var"
}

# --- Web (HTTP/HTTPS) kontrolleri --------------------------------------------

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

# Bir hedefin sonuç satırlarını (stdin) yorumlar: ping yanıtı yok ama aynı sunucuya port ya da
# web bağlantısı kurulabildiyse sunucu çalışıyordur, ping'i engelleyen bir güvenlik duvarı vardır
# (ör. pardus.org.tr). Bu durumda PING satırı başarısız değil uyarı olur.
# Yorumlanmış satırları yazar; hâlâ başarısız bir kontrol varsa 1 döner.
ping_sonucunu_yorumla() {
    awk -F'\t' -v OFS='\t' '
        { satir[++n] = $0; kontrol[n] = $3; sonuc[n] = $4 }
        ($3 ~ /^PORT / && $4 == "BASARILI") || ($3 ~ /^HTTPS?$/ && ($4 == "BASARILI" || $4 == "UYARI")) { baglanti = 1 }
        END {
            for (i = 1; i <= n; i++) {
                if (baglanti && kontrol[i] == "PING" && sonuc[i] == "BASARISIZ") {
                    split(satir[i], a, "\t")
                    a[4] = "UYARI"; a[5] = "yanıt yok, ping engelli olabilir (TCP bağlantısı kuruldu)"
                    satir[i] = a[1] OFS a[2] OFS a[3] OFS a[4] OFS a[5]
                    sonuc[i] = "UYARI"
                }
                print satir[i]
                if (sonuc[i] == "BASARISIZ") basarisiz = 1
            }
            exit basarisiz
        }'
}

# Bir hedefi kontrol eder; ping'i engelleyen sunucular ping_sonucunu_yorumla ile ayrılır.
# Kullanım: hedef_kontrol <ad> <adres ya da web adresi> [port...]
hedef_kontrol() {
    local satirlar
    # Boru yerine değişken: pipefail açıkken boru, kontrolün kendi çıkış kodunu (ping başarısız = 1)
    # döndürürdü; sonucu yalnızca yorumlanmış satırlar belirlemeli.
    satirlar="$(hedef_kontrollerini_calistir "$@")"
    ping_sonucunu_yorumla <<< "$satirlar"
}

# Hedefin bütün kontrollerini çalıştırır. Hedef web adresiyse (http:// ya da https://) önce makine
# adı DNS, ping ve port kontrolünden geçer, ardından web kontrolü yapılır.
# Kullanım: hedef_kontrollerini_calistir <ad> <adres ya da web adresi> [port...]
hedef_kontrollerini_calistir() {
    local ad="$1" hedef="$2"
    shift 2
    local sema makine port yol kod=0

    if ! url_mi "$hedef"; then
        sunucu_kontrol "$ad" "$hedef" "$@"
        return
    fi

    read -r sema makine port yol < <(url_ayristir "$hedef")
    sunucu_kontrol "$ad" "$makine" "$@" || kod=$?
    if (( kod == 2 )); then
        # İsim çözülemediyse web kontrolünün de anlamı yok
        if [[ "$sema" == "https" ]]; then
            sonuc_yaz "$ad" "$makine" "HTTPS" "ATLANDI" "isim çözülemedi"
            sonuc_yaz "$ad" "$makine" "SSL" "ATLANDI" "isim çözülemedi"
        else
            sonuc_yaz "$ad" "$makine" "HTTP" "ATLANDI" "isim çözülemedi"
        fi
        return 1
    fi
    web_kontrol "$ad" "$hedef" || kod=1
    (( kod == 0 ))
}

# Sunucu listesi dosyasındaki her sunucuyu kontrol eder, sonuç satırlarını yazar.
# Dosya biçimi (boşlukla ayrılmış):  ad  adres  [port1,port2,...]
# adres yerine web adresi de yazılabilir (ör. https://pardus.org.tr/); o zaman web kontrolü de yapılır.
# Hatalı satırlar satır numarasıyla uyarılıp atlanır.
# Kullanım: sunucu_listesi_kontrol [dosya]   (verilmezse ayardaki SUNUCU_LISTESI)
sunucu_listesi_kontrol() {
    local dosya="${1:-$SUNUCU_LISTESI}"
    local satir_no=0 kontrol_sayisi=0 basarisiz_var=0
    local ad adres port_metni fazla port
    local portlar=()

    if [[ ! -f "$dosya" ]]; then
        hata_ver "Sunucu listesi bulunamadı: $dosya" "$KOD_HATALI_GIRDI"
    elif [[ ! -r "$dosya" ]]; then
        hata_ver "Sunucu listesi okunamıyor (izin yok): $dosya" "$KOD_YETKI_YOK"
    fi

    # SC2094: Döngü liste dosyasını okur; uyari_ver ise log dosyasına yazar (farklı dosyalar).
    # ShellCheck, uyarı metnindeki $(basename "$dosya") yüzünden aynı dosya sanıyor.
    # shellcheck disable=SC2094
    while read -r ad adres port_metni fazla; do
        satir_no=$((satir_no + 1))

        # Boş satırları ve # ile başlayan yorumları atla
        [[ -z "$ad" || "$ad" =~ ^# ]] && continue

        if [[ -z "$adres" || -n "$fazla" ]]; then
            uyari_ver "$(basename "$dosya") satır $satir_no atlandı: biçim 'ad adres [port1,port2]' olmalı"
            continue
        fi
        if ! hedef_gecerli_mi "$adres"; then
            uyari_ver "$(basename "$dosya") satır $satir_no atlandı: geçersiz adres '$adres'"
            continue
        fi

        # "80,443" -> (80 443)
        IFS=',' read -r -a portlar <<< "$port_metni"
        for port in "${portlar[@]}"; do
            if ! port_gecerli_mi "$port"; then
                uyari_ver "$(basename "$dosya") satır $satir_no atlandı: geçersiz port '$port'"
                continue 2
            fi
        done

        hedef_kontrol "$ad" "$adres" "${portlar[@]}" || basarisiz_var=1
        kontrol_sayisi=$((kontrol_sayisi + 1))
    done < "$dosya"

    if [[ $kontrol_sayisi -eq 0 ]]; then
        hata_ver "Sunucu listesinde kontrol edilecek geçerli satır yok: $dosya" "$KOD_HATALI_GIRDI"
    fi
    log_yaz "BILGI" "$kontrol_sayisi sunucu kontrol edildi ($dosya)"
    return "$basarisiz_var"
}

# Sonuç satırlarını (stdin) okunabilir bir tablo ve özet olarak yazar.
# Kullanım: sunucu_listesi_kontrol | kontrol_sonuclarini_goster
kontrol_sonuclarini_goster() {
    local ad adres kontrol sonuc ayrinti etiket
    local basarili=0 yavas=0 uyari=0 basarisiz=0 atlanan=0

    printf '%-6s  %-14s %-22s %-10s %s\n' "DURUM" "SUNUCU" "ADRES" "KONTROL" "AYRINTI"
    while IFS=$'\t' read -r ad adres kontrol sonuc ayrinti; do
        case "$sonuc" in
            BASARILI)  etiket="[ OK ]"; basarili=$((basarili + 1)) ;;
            YAVAS)     etiket="[ !! ]"; yavas=$((yavas + 1)) ;;
            UYARI)     etiket="[ !! ]"; uyari=$((uyari + 1)) ;;
            BASARISIZ) etiket="[HATA]"; basarisiz=$((basarisiz + 1)) ;;
            *)         etiket="[ -- ]"; atlanan=$((atlanan + 1)) ;;
        esac
        printf '%-6s  %-14s %-22s %-10s %s\n' "$etiket" "$ad" "$adres" "$kontrol" "$ayrinti"
    done

    echo
    local ozet="Özet: $basarili başarılı"
    [[ $yavas -gt 0 ]] && ozet+=", $yavas yavaş"
    [[ $uyari -gt 0 ]] && ozet+=", $uyari uyarı"
    echo "$ozet, $basarisiz başarısız, $atlanan atlandı"
}

# --- Dinlenen portlar ------------------------------------------------------

# Dinlenen TCP/UDP portlarını ve onları kullanan programları yazar.
# Çıktı: her satırda "protokol port adres program", porta göre sıralı.
# Program adlarını görmek için root gerekir; değilse program "-" olur.
dinlenen_portlar() {
    # ss -tulnp sütunları: Netid State Recv-Q Send-Q Yerel:Port Uzak:Port Süreç
    # awk: yerel adresi son ':' işaretinden adres ve porta böler ([::]:22, 0.0.0.0:22)
    # sed: users:(("sshd",pid=612,fd=3)) -> sshd
    # sort: porta göre sayısal, sonra protokole göre sıralar; -u aynı protokol ve portu
    #       (ör. aynı programın IPv4 ve IPv6 satırları) tek satıra indirir
    ss -tulnp 2>> "$LOG_DOSYASI" \
        | awk 'NR > 1 {
                   adres = $5; port = $5
                   sub(/:[^:]*$/, "", adres)
                   sub(/.*:/, "", port)
                   print $1, port, adres, ($7 == "" ? "-" : $7)
               }' \
        | sed -E 's/users:\(\("([^"]+)".*/\1/' \
        | sort -k2,2n -k1,1 -u
}

# Adres yalnızca bu makineden mi erişilebilir? (127.0.0.0/8, ::1)
yerel_adres_mi() {
    [[ "$1" =~ ^127\. || "$1" == "[::1]" || "$1" == "::1" ]]
}

# Çekirdeğin geçici (ephemeral) port aralığını "alt üst" olarak yazar, ör. "32768 60999".
# Bu aralıktaki UDP soketleri genelde istemci programların açtığı ve her açılışta numarası
# değişen soketlerdir; izin dışı port uyarısı vermez.
gecici_port_araligi() {
    local alt ust
    read -r alt ust < /proc/sys/net/ipv4/ip_local_port_range 2>/dev/null || { alt=32768; ust=60999; }
    echo "$alt $ust"
}

# Dinlenen portları izin durumuyla birlikte yazar:
#   "durum protokol port adres program"
# durum: IZINLI, YEREL (yalnızca bu makineden erişilebilir), GECICI (geçici aralıkta UDP),
# BEKLENMEYEN (izinli listede yok ve dışarıya açık) ya da IZINLI_PORTLAR boşsa "-".
# CLI tablosu ve grafik arayüz bu satırları kendi biçiminde gösterir.
dinlenen_portlar_durumlu() {
    local liste protokol port adres program durum portlar gecici_alt gecici_ust
    local -A izinli=()

    liste="$(dinlenen_portlar)" || return 1
    [[ -n "$liste" ]] || return 0
    read -r gecici_alt gecici_ust < <(gecici_port_araligi)

    # İzinli portları ilişkisel diziye koy: izinli[22]=1 (aramak için tek adım)
    if [[ -n "$IZINLI_PORTLAR" ]]; then
        IFS=',' read -r -a portlar <<< "$IZINLI_PORTLAR"
        for port in "${portlar[@]}"; do
            izinli[$((10#$port))]=1
        done
    fi

    while read -r protokol port adres program; do
        if [[ ${#izinli[@]} -eq 0 ]]; then
            durum="-"
        elif [[ -n "${izinli[$port]:-}" ]]; then
            durum="IZINLI"
        elif yerel_adres_mi "$adres"; then
            durum="YEREL"
        elif [[ "$protokol" == "udp" && $port -ge $gecici_alt && $port -le $gecici_ust ]]; then
            durum="GECICI"
        else
            durum="BEKLENMEYEN"
        fi
        echo "$durum $protokol $port $adres $program"
    done <<< "$liste"
}

# Dinlenen portları okunabilir bir tablo olarak yazar.
# IZINLI_PORTLAR doluysa listede olmayan ve dışarıya açık portlar [ !! ] ile işaretlenir;
# böyle bir port varsa 1 döner (betikler ve cron bunu kullanabilir).
dinlenen_portlari_goster() {
    local liste durum protokol port adres program etiket aralik
    local beklenmeyen=()

    if ! root_mu; then
        uyari_ver "Root olmadan başka kullanıcılara ait programların adları görünmez. Tam liste için: sudo $(basename "$0") --portlar"
    fi

    if ! liste="$(dinlenen_portlar_durumlu)"; then
        uyari_ver "Port listesi alınamadı, ayrıntı için: $LOG_DOSYASI"
        return 1
    fi
    if [[ -z "$liste" ]]; then
        echo "Dinlenen port yok."
        return 0
    fi

    if [[ -n "$IZINLI_PORTLAR" ]]; then
        printf '%-8s %-6s %-7s %-26s %s\n' "DURUM" "PROTO" "PORT" "ADRES" "PROGRAM"
    else
        printf '%-6s %-7s %-26s %s\n' "PROTO" "PORT" "ADRES" "PROGRAM"
    fi
    while read -r durum protokol port adres program; do
        case "$durum" in
            -)           printf '%-6s %-7s %-26s %s\n' "$protokol" "$port" "$adres" "$program"; continue ;;
            IZINLI)      etiket="[ OK ]" ;;
            YEREL)       etiket="[yerel]" ;;
            GECICI)      etiket="[geçici]" ;;
            BEKLENMEYEN) etiket="[ !! ]"; beklenmeyen+=("$port/$protokol") ;;
        esac
        printf '%-8s %-6s %-7s %-26s %s\n' "$etiket" "$protokol" "$port" "$adres" "$program"
    done <<< "$liste"

    log_yaz "BILGI" "Dinlenen portlar listelendi ($(wc -l <<< "$liste") satır)"

    if [[ -n "$IZINLI_PORTLAR" ]]; then
        aralik="$(gecici_port_araligi)"
        echo
        if [[ ${#beklenmeyen[@]} -eq 0 ]]; then
            echo "Beklenmeyen port yok. İzinli portlar: $IZINLI_PORTLAR"
        else
            echo "UYARI: ${#beklenmeyen[@]} beklenmeyen port dışarıya açık: ${beklenmeyen[*]}"
            echo "İzinli portlar: $IZINLI_PORTLAR (agtani.conf → IZINLI_PORTLAR)"
        fi
        echo "[yerel]: yalnızca bu makineden erişilebilir · [geçici]: UDP geçici port aralığı (${aralik/ /-})"
        if [[ ${#beklenmeyen[@]} -gt 0 ]]; then
            log_yaz "UYARI" "Beklenmeyen dinlenen port: ${beklenmeyen[*]}"
            return 1
        fi
    fi
}
