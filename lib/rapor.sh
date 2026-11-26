#!/usr/bin/env bash
#
# Rapor üretimi: ağ bilgileri ve sunucu kontrol sonuçlarını tarihli bir dosyaya yazar.
# Cron bu dosyadaki rapor_olustur fonksiyonunu çalıştırır.

# Sonuç satırlarından (stdin) sunucu başına tek satırlık özet çıkarır.
# Bir sunucunun bir kontrolü bile başarısızsa sunucu BAŞARISIZ sayılır ve
# başarısız kontroller parantez içinde listelenir.
sunucu_ozeti() {
    awk -F'\t' '
        # Sunucuları listedeki sırayla tutmak için ilk görülme sırası
        !($1 in durum) { sira[++adet] = $1; durum[$1] = "BAŞARILI"; adres[$1] = $2 }
        $4 == "BASARISIZ" {
            durum[$1] = "BAŞARISIZ"
            hatalar[$1] = (hatalar[$1] == "" ? $3 : hatalar[$1] ", " $3)
        }
        END {
            for (i = 1; i <= adet; i++) {
                ad = sira[i]
                ek = (hatalar[ad] == "" ? "" : " (" hatalar[ad] ")")
                printf "  %-14s %-22s %s%s\n", ad, adres[ad], durum[ad], ek
                if (durum[ad] == "BAŞARILI") basarili++; else basarisiz++
            }
            printf "\n  %d sunucudan %d tanesi erişilebilir, %d tanesinde sorun var.\n",
                   adet, basarili, basarisiz
        }'
}

# Rapor dosyasını oluşturur ve yolunu stdout'a yazar.
# Çıkış kodu: 0 bütün kontroller başarılı, 1 en az biri başarısız, 2+ dosya ya da dizin hatası.
# Kullanım: rapor_olustur [sunucu_listesi]
rapor_olustur() {
    local liste="${1:-$SUNUCU_LISTESI}"
    local rapor_dosyasi sonuclar kod

    if ! mkdir -p "$RAPOR_DIZINI" 2>> "$LOG_DOSYASI"; then
        uyari_ver "Rapor dizini oluşturulamadı: $RAPOR_DIZINI"
        return "$KOD_YETKI_YOK"
    fi
    rapor_dosyasi="$RAPOR_DIZINI/rapor-$(date '+%Y%m%d-%H%M%S').txt"

    # Kontroller alt kabukta çalışır; liste dosyası hatalıysa mesaj orada verilir
    sonuclar="$(sunucu_listesi_kontrol "$liste")"
    kod=$?
    if [[ $kod -gt 1 ]]; then
        return "$kod"
    fi

    {
        echo "Pardus Ağ Tanılama Raporu"
        echo "Tarih   : $(date '+%Y-%m-%d %H:%M:%S')"
        echo "Makine  : $(hostname)"
        echo "Liste   : $liste"
        echo
        echo "== Ağ Bilgileri =="
        ag_bilgisi_goster
        echo
        echo "== Sunucu Özeti =="
        sunucu_ozeti <<< "$sonuclar"
        echo
        echo "== Sunucu Kontrolleri (ayrıntılı) =="
        kontrol_sonuclarini_goster <<< "$sonuclar"
    } > "$rapor_dosyasi" 2>> "$LOG_DOSYASI"

    if [[ ! -s "$rapor_dosyasi" ]]; then
        uyari_ver "Rapor dosyası yazılamadı: $rapor_dosyasi"
        return "$KOD_YETKI_YOK"
    fi

    log_yaz "BILGI" "Rapor oluşturuldu: $rapor_dosyasi"
    echo "$rapor_dosyasi"
    return "$kod"
}
