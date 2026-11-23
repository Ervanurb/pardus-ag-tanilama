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
