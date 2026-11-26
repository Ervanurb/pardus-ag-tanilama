#!/usr/bin/env bash
#
# Rapor üretimi: ağ bilgileri ve sunucu kontrol sonuçlarını tarihli bir dosyaya yazar.
# Cron bu dosyadaki rapor_olustur fonksiyonunu çalıştırır.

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
        echo "== Sunucu Kontrolleri =="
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
