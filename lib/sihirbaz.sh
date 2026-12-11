#!/usr/bin/env bash
#
# İnternet sorunu tanılama sihirbazı.
# "İnternet çalışmıyor" durumunu en alttan başlayarak adım adım daraltır:
# arayüz ve IP → ağ geçidi → ağ geçidine erişim → dış ağa erişim → DNS → web.
# İlk başarısız adımda durur, kalan adımları atlar ve soruna göre öneri verir.
# Ağ işlerini core.sh'deki fonksiyonlarla yapar (ip_adresleri, ag_gecidi, ping_at, ...).

# Adımlar sırayla çalışır; her adım için sihirbaz_<ad> fonksiyonu vardır.
SIHIRBAZ_ADIMLARI=(arayuz gecit gecit_erisim dis_erisim dns_tanimli dns_cozum web)

declare -A SIHIRBAZ_BASLIK=(
    [arayuz]="Arayüz ve IP adresi"
    [gecit]="Varsayılan ağ geçidi"
    [gecit_erisim]="Ağ geçidine erişim"
    [dis_erisim]="Dış ağa (internete) erişim"
    [dns_tanimli]="DNS sunucusu tanımı"
    [dns_cozum]="İsim çözümleme (DNS)"
    [web]="Web bağlantısı (HTTPS)"
)

# Adım başarısız olursa kullanıcıya gösterilecek teşhis ve öneri
declare -A SIHIRBAZ_ONERI=(
    [arayuz]="Hiçbir ağ arayüzünde IPv4 adresi yok. Kablonun takılı ya da Wi-Fi'nin bağlı olduğunu kontrol edin; adres DHCP'den alınamıyor olabilir (bağlantıları görmek için: nmcli device status)."
    [gecit]="Varsayılan ağ geçidi tanımlı değil, makine yerel ağın dışına çıkamaz. Ağ bağlantısını kapatıp açın ya da ağ ayarlarında ağ geçidini kontrol edin."
    [gecit_erisim]="Ağ geçidine (modem / yönlendirici) ulaşılamıyor. Modemin açık olduğunu, kablo ya da Wi-Fi bağlantısını kontrol edin."
    [dis_erisim]="Yerel ağ çalışıyor ama internete çıkılamıyor. Sorun modemde ya da internet servis sağlayıcısında olabilir; modemi yeniden başlatmayı deneyin."
    [dns_tanimli]="DNS sunucusu tanımlı değil: IP adresleriyle internete çıkılabiliyor ama alan adları çözülemez. Ağ ayarlarına bir DNS sunucusu ekleyin (ör. 1.1.1.1)."
    [dns_cozum]="İnternete çıkılabiliyor ama DNS sunucuları yanıt vermiyor. Ağ ayarlarında başka bir DNS sunucusu deneyin (ör. 1.1.1.1 ya da 8.8.8.8)."
    [web]="Alan adları çözülüyor ama web sunucusuna (443) bağlanılamıyor. Bir güvenlik duvarı ya da vekil sunucu (proxy) bağlantıyı engelliyor olabilir."
)

# Dış ağ denemesi için iyi bilinen adresler (biri yanıt verirse yeterli)
SIHIRBAZ_DIS_ADRESLER=(1.1.1.1 8.8.8.8)
# DNS ve web adımlarında kullanılan alan adı
SIHIRBAZ_TEST_ALANI="pardus.org.tr"

# --- Adımlar -----------------------------------------------------------------
# Her adım ayrıntıyı stdout'a yazar; başarılıysa 0, değilse 1 döner.

sihirbaz_arayuz() {
    local adresler
    adresler="$(ip_adresleri)"
    if [[ -z "$adresler" ]]; then
        echo "IPv4 adresi atanmış arayüz yok"
        return 1
    fi
    # "enp0s3 10.0.2.15/24" satırlarını "enp0s3 10.0.2.15/24, wlan0 ..." biçiminde birleştir
    paste -sd ',' <<< "$adresler" | sed 's/,/, /g'
}

sihirbaz_gecit() {
    local adres arayuz
    read -r adres arayuz < <(ag_gecidi)
    if [[ -z "$adres" ]]; then
        echo "tanımlı değil"
        return 1
    fi
    echo "$adres ($arayuz)"
}

# Bazı modemler ping'e yanıt vermez. O durumda dış ağa erişim varsa ağ geçidi
# çalışıyor demektir; adım başarılı sayılır ve not düşülür.
sihirbaz_gecit_erisim() {
    local adres gecikme dis
    read -r adres _ < <(ag_gecidi)
    if gecikme="$(ping_at "$adres")"; then
        echo "$adres yanıt veriyor, ortalama ${gecikme:-?} ms"
    elif dis="$(sihirbaz_dis_erisim)"; then
        echo "$adres ping'e yanıt vermiyor ama dış ağa ulaşılıyor (modem ping'i engelliyor olabilir)"
    else
        echo "$adres yanıt vermiyor"
        return 1
    fi
}

# Ping engellenmiş olabilir; ping yanıtı yoksa aynı adreslere TCP 443 denenir.
sihirbaz_dis_erisim() {
    local adres gecikme
    for adres in "${SIHIRBAZ_DIS_ADRESLER[@]}"; do
        if gecikme="$(ping_at "$adres")"; then
            echo "$adres yanıt veriyor, ortalama ${gecikme:-?} ms"
            return 0
        fi
    done
    for adres in "${SIHIRBAZ_DIS_ADRESLER[@]}"; do
        if port_acik_mi "$adres" 443; then
            echo "ping yanıtı yok ama $adres:443 bağlantısı kuruldu (ping engelli olabilir)"
            return 0
        fi
    done
    echo "${SIHIRBAZ_DIS_ADRESLER[*]} adreslerine ulaşılamıyor"
    return 1
}

sihirbaz_dns_tanimli() {
    local sunucular
    sunucular="$(dns_sunuculari)"
    if [[ -z "$sunucular" ]]; then
        echo "tanımlı değil"
        return 1
    fi
    paste -sd ',' <<< "$sunucular" | sed 's/,/, /g'
}

sihirbaz_dns_cozum() {
    local cozulen
    if cozulen="$(isim_coz "$SIHIRBAZ_TEST_ALANI")"; then
        echo "$SIHIRBAZ_TEST_ALANI → $cozulen"
    else
        echo "$SIHIRBAZ_TEST_ALANI çözülemedi"
        return 1
    fi
}

sihirbaz_web() {
    if port_acik_mi "$SIHIRBAZ_TEST_ALANI" 443; then
        echo "$SIHIRBAZ_TEST_ALANI:443 bağlantısı kuruldu"
    else
        echo "$SIHIRBAZ_TEST_ALANI:443 bağlantısı kurulamadı"
        return 1
    fi
}

# --- Sihirbaz ----------------------------------------------------------------

# Adımları sırayla çalıştırır ve sonuçları sekmeyle ayrılmış satırlar olarak yazar:
#   no <TAB> başlık <TAB> sonuç <TAB> ayrıntı      (sonuç: BASARILI, BASARISIZ, ATLANDI)
# Bir adım başarısız olursa kalan adımlar atlanır ve en sona "TESHIS <TAB> adım" yazılır.
# Çıkış kodu: 0 bağlantı çalışıyor, 1 sorun bulundu.
internet_sihirbazi() {
    local adim ayrinti no=0 sorunlu=""

    for adim in "${SIHIRBAZ_ADIMLARI[@]}"; do
        no=$((no + 1))
        if [[ -n "$sorunlu" ]]; then
            printf '%s\t%s\t%s\t%s\n' "$no" "${SIHIRBAZ_BASLIK[$adim]}" "ATLANDI" "önceki adım başarısız"
            continue
        fi

        if ayrinti="$("sihirbaz_$adim")"; then
            printf '%s\t%s\t%s\t%s\n' "$no" "${SIHIRBAZ_BASLIK[$adim]}" "BASARILI" "$ayrinti"
        else
            printf '%s\t%s\t%s\t%s\n' "$no" "${SIHIRBAZ_BASLIK[$adim]}" "BASARISIZ" "$ayrinti"
            sorunlu="$adim"
        fi
    done

    if [[ -n "$sorunlu" ]]; then
        printf 'TESHIS\t%s\n' "$sorunlu"
        log_yaz "UYARI" "Sihirbaz: sorun bulundu, adım '${SIHIRBAZ_BASLIK[$sorunlu]}'"
        return 1
    fi
    log_yaz "BILGI" "Sihirbaz: internet bağlantısı çalışıyor"
}

# Sihirbaz satırlarını (stdin) okunabilir biçimde yazar.
# Türkçe harfler printf genişliğinde bayt olarak sayıldığı için sütun hizalanmaz;
# başlık ve ayrıntı aynı satırda iki noktayla ayrılır.
sihirbaz_sonucunu_goster() {
    local no baslik sonuc ayrinti etiket teshis=""

    echo "İnternet bağlantısı adım adım kontrol edildi:"
    echo
    while IFS=$'\t' read -r no baslik sonuc ayrinti; do
        if [[ "$no" == "TESHIS" ]]; then
            teshis="$baslik"
            continue
        fi
        case "$sonuc" in
            BASARILI)  etiket="[ OK ]" ;;
            BASARISIZ) etiket="[HATA]" ;;
            *)         etiket="[ -- ]" ;;
        esac
        echo "$etiket  $no. $baslik: $ayrinti"
    done

    echo
    if [[ -n "$teshis" ]]; then
        echo "Teşhis: ${SIHIRBAZ_ONERI[$teshis]}"
    else
        echo "Sonuç: İnternet bağlantısı çalışıyor."
    fi
}
