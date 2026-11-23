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
alan_adi_gecerli_mi() {
    # Yalnızca rakam ve noktadan oluşuyorsa (ör. 999.1.1.1) alan adı değil, hatalı IP'dir
    [[ "$1" =~ ^[0-9.]+$ ]] && return 1
    [[ ${#1} -le 253 ]] || return 1
    [[ "$1" =~ ^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(\.[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)*$ ]]
}

# Sunucu adresi olarak kabul edilir mi? (IPv4 ya da alan adı)
adres_gecerli_mi() {
    ip_gecerli_mi "$1" || alan_adi_gecerli_mi "$1"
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
