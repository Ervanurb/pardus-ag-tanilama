#!/usr/bin/env bash
#
# Cron ile zamanlama: rapor üretimini kullanıcının crontab'ına ekler, kaldırır, gösterir.
# Aracın satırı sondaki işaret yorumundan tanınır; böylece kullanıcının başka
# cron görevlerine dokunulmaz.

readonly CRON_ISARETI="# agtani-rapor"

# Kullanıcının mevcut crontab'ını yazar. Hiç crontab yoksa boş döner.
crontab_oku() {
    # crontab yoksa "no crontab for kullanıcı" der ve 1 döner; bu bir hata değildir
    crontab -l 2>/dev/null || true
}

# Aracın cron satırını yazar (yoksa boş).
cron_satiri() {
    crontab_oku | grep -F "$CRON_ISARETI"
}

# Aracın satırı dışındaki cron satırlarını yazar.
# Başka satır yoksa grep 1 döner; pipefail bunu hata saymasın diye || true.
diger_cron_satirlari() {
    crontab_oku | grep -vF "$CRON_ISARETI" || true
}

# Verilen metni kullanıcının crontab'ı olarak kaydeder.
# Mevcut crontab önce değişkene okunmalı: aynı pipe'ta hem okuyup hem yazmak
# crontab'ı okunmadan boşaltabilir ve kullanıcının başka görevleri silinir.
crontab_yaz() {
    printf '%s' "$1" | crontab - 2>> "$LOG_DOSYASI"
}

# Rapor görevini her <dakika> dakikada bir çalışacak şekilde ekler.
# Görev zaten varsa yeni aralıkla değiştirilir; aynı satır iki kez eklenmez.
# Kullanım: cron_ekle <dakika>   (1-59)
cron_ekle() {
    local dakika="$1"
    local yeni_satir digerleri

    if ! sayi_mi "$dakika" || [[ $dakika -gt 59 ]]; then
        hata_ver "Dakika 1 ile 59 arasında bir tam sayı olmalı: '$dakika'" "$KOD_HATALI_GIRDI"
    fi

    # Cron farklı bir dizinden ve kısa PATH ile çalıştırır; bu yüzden mutlak yol kullanılır.
    # Çıktı atılır, hatalar log dosyasına eklenir.
    yeni_satir="*/$dakika * * * * \"$PROJE_DIZINI/agtani.sh\" --rapor >/dev/null 2>> \"$LOG_DOSYASI\" $CRON_ISARETI"

    # Eski satırı çıkar, yenisini sona ekle, crontab'ı tek seferde yaz
    digerleri="$(diger_cron_satirlari)"
    if ! crontab_yaz "${digerleri:+$digerleri$'\n'}$yeni_satir"$'\n'; then
        hata_ver "Cron görevi eklenemedi, ayrıntı için: $LOG_DOSYASI"
    fi

    log_yaz "BILGI" "Cron görevi eklendi: her $dakika dakikada bir rapor"
    echo "Rapor görevi eklendi: her $dakika dakikada bir çalışacak."
}

# Rapor görevini crontab'dan kaldırır. Görev yoksa bilgi verir.
cron_kaldir() {
    local digerleri

    if [[ -z "$(cron_satiri)" ]]; then
        echo "Kaldırılacak rapor görevi yok."
        return 0
    fi

    digerleri="$(diger_cron_satirlari)"
    if ! crontab_yaz "${digerleri:+$digerleri$'\n'}"; then
        hata_ver "Cron görevi kaldırılamadı, ayrıntı için: $LOG_DOSYASI"
    fi

    log_yaz "BILGI" "Cron görevi kaldırıldı"
    echo "Rapor görevi cron'dan kaldırıldı."
}

# Rapor görevinin durumunu yazar.
cron_durumu() {
    local satir dakika
    satir="$(cron_satiri)"

    if [[ -z "$satir" ]]; then
        echo "Rapor görevi cron'da tanımlı değil."
        return 1
    fi

    # "*/15 * * * * ..." satırından aralığı çek
    dakika="$(sed -E 's|^\*/([0-9]+) .*|\1|' <<< "$satir")"
    echo "Rapor görevi tanımlı: her $dakika dakikada bir çalışıyor."
    echo "Raporlar: $RAPOR_DIZINI"
}
