#!/usr/bin/env bash
#
# Erişim geçmişi: her raporun sunucu sonuçları bir CSV dosyasına eklenir; --gecmis bu dosyadan
# sunucu başına erişilebilirlik yüzdesini, ortalama gecikmeyi ve son kesintiyi hesaplar.
# Cron düzenli rapor ürettiği için geçmiş kendiliğinden birikir.
#
# CSV biçimi (ilk satır başlık):
#   tarih,zaman_damgasi,sunucu,adres,durum,ort_ms
#   2026-12-14 10:30:00,1765708200,pardus,pardus.org.tr,BASARISIZ,
# durum sunucunun o andaki genel durumudur: BASARILI, YAVAS, UYARI ya da BASARISIZ.
# ort_ms ortalama ping gecikmesidir; ping yanıtı yoksa boş kalır.

GECMIS_BASLIGI="tarih,zaman_damgasi,sunucu,adres,durum,ort_ms"

# Kontrol sonuç satırlarından (stdin) sunucu başına bir CSV satırı üretir.
# Durum önceliği: BASARISIZ > YAVAS > UYARI > BASARILI (bir kontrol bile başarısızsa sunucu başarısız).
# Kullanım: gecmis_satirlari <tarih> <zaman_damgasi>
gecmis_satirlari() {
    LC_ALL=C awk -F'\t' -v tarih="$1" -v zaman="$2" '
        BEGIN { oncelik["BASARILI"] = 0; oncelik["UYARI"] = 1; oncelik["YAVAS"] = 2; oncelik["BASARISIZ"] = 3 }
        !($1 in durum) { sira[++adet] = $1; adres[$1] = $2; durum[$1] = "BASARILI" }
        ($4 in oncelik) && oncelik[$4] > oncelik[durum[$1]] { durum[$1] = $4 }
        # "min/ort/maks 21.9/24.7/28.3 ms" -> 2. sayı ortalama
        $3 == "PING" && match($5, /[0-9.]+\/[0-9.]+\/[0-9.]+/) {
            split(substr($5, RSTART, RLENGTH), g, "/")
            ort[$1] = g[2]
        }
        END {
            for (i = 1; i <= adet; i++) {
                ad = sira[i]
                # CSV alan ayırıcısı ad içinde geçmesin
                temiz = ad; gsub(/,/, "_", temiz)
                print tarih "," zaman "," temiz "," adres[ad] "," durum[ad] "," ort[ad]
            }
        }'
}

# Kontrol sonuçlarını (stdin) geçmiş dosyasına ekler; GECMIS_GUN'den eski satırları siler.
# Geçmiş yazılamazsa yalnızca uyarı verilir: rapor yine de üretilmiş sayılır.
gecmise_ekle() {
    local simdi tarih sinir gecici
    simdi="$(date +%s)"
    tarih="$(date -d "@$simdi" '+%Y-%m-%d %H:%M:%S')"

    if ! mkdir -p "$(dirname "$GECMIS_DOSYASI")" 2>> "$LOG_DOSYASI"; then
        uyari_ver "Geçmiş dizini oluşturulamadı: $(dirname "$GECMIS_DOSYASI")"
        return 1
    fi
    [[ -s "$GECMIS_DOSYASI" ]] || echo "$GECMIS_BASLIGI" > "$GECMIS_DOSYASI" 2>> "$LOG_DOSYASI"
    if ! gecmis_satirlari "$tarih" "$simdi" >> "$GECMIS_DOSYASI" 2>> "$LOG_DOSYASI"; then
        uyari_ver "Geçmiş dosyasına yazılamadı: $GECMIS_DOSYASI"
        return 1
    fi

    # Saklama süresinden eski ölçümleri at (başlık satırı korunur)
    sinir=$(( simdi - GECMIS_GUN * 86400 ))
    if awk -F, -v sinir="$sinir" 'NR > 1 && $2 < sinir { eski = 1; exit } END { exit !eski }' "$GECMIS_DOSYASI"; then
        gecici="$(mktemp)" || return 1
        awk -F, -v sinir="$sinir" 'NR == 1 || $2 >= sinir' "$GECMIS_DOSYASI" > "$gecici" \
            && mv "$gecici" "$GECMIS_DOSYASI"
        log_yaz "BILGI" "Geçmişten $GECMIS_GUN günden eski ölçümler silindi"
    fi
}

# Saniye cinsinden süreyi okunabilir yazar: "45 dk", "3 sa 20 dk", "2 gün 4 sa".
sure_metni() {
    local sn="$1"
    if (( sn < 3600 )); then
        echo "$(( (sn + 59) / 60 )) dk"
    elif (( sn < 86400 )); then
        echo "$(( sn / 3600 )) sa $(( sn % 3600 / 60 )) dk"
    else
        echo "$(( sn / 86400 )) gün $(( sn % 86400 / 3600 )) sa"
    fi
}

# Son <gün> günün geçmişini sunucu başına özetler. Çıktı sekmeyle ayrılmış satırlardır:
#   ad  adres  erişilebilirlik_yüzdesi  ölçüm_sayısı  ort_gecikme  kesinti_sayısı
#   son_kesinti_başı  son_kesinti_sonu  son_kesinti_saniye
# Kesinti, art arda gelen BASARISIZ ölçümlerdir; ilk başarısız ölçümden sonraki ilk başarılı
# ölçüme kadar sürdüğü kabul edilir. Kesinti hâlâ sürüyorsa sonu "sürüyor", süresi son ölçüme kadardır.
# Ölçüm yoksa hiçbir şey yazmaz.
# Kullanım: gecmis_verisi <gün>
gecmis_verisi() {
    local sinir
    [[ -r "$GECMIS_DOSYASI" ]] || return 0
    sinir=$(( $(date +%s) - $1 * 86400 ))
    LC_ALL=C awk -F, -v sinir="$sinir" '
        NR == 1 || $2 < sinir { next }
        !($3 in olcum) { sira[++adet] = $3 }
        {
            ad = $3; adres[ad] = $4; olcum[ad]++; son_zaman[ad] = $2; son_tarih[ad] = $1
            if ($5 != "BASARISIZ") erisilebilir[ad]++
            if ($6 != "") { toplam[ad] += $6; gecikme_sayisi[ad]++ }
            if ($5 == "BASARISIZ") {
                if (!kesik[ad]) { kesik[ad] = 1; bas_tarih[ad] = $1; bas_zaman[ad] = $2; kesinti[ad]++ }
            } else if (kesik[ad]) {
                kesik[ad] = 0
                son_bas[ad] = bas_tarih[ad]; son_bit[ad] = $1; son_sure[ad] = $2 - bas_zaman[ad]
            }
        }
        END {
            for (i = 1; i <= adet; i++) {
                ad = sira[i]
                if (kesik[ad]) {
                    son_bas[ad] = bas_tarih[ad]; son_bit[ad] = "sürüyor"; son_sure[ad] = son_zaman[ad] - bas_zaman[ad]
                }
                printf "%s\t%s\t%.1f\t%d\t%s\t%d\t%s\t%s\t%s\n", ad, adres[ad],
                       erisilebilir[ad] * 100 / olcum[ad], olcum[ad],
                       (gecikme_sayisi[ad] ? sprintf("%.1f", toplam[ad] / gecikme_sayisi[ad]) : "-"),
                       kesinti[ad], son_bas[ad], son_bit[ad], son_sure[ad]
            }
        }' "$GECMIS_DOSYASI"
}

# "2026-12-14 09:05:00" -> "14.12 09:05"
kisa_tarih() {
    echo "${1:8:2}.${1:5:2} ${1:11:5}"
}

# Son kesintiyi tek satırda yazar: "12.12 03:10 → 03:40 (30 dk)", "14.12 09:00 → sürüyor (2 sa 5 dk)".
# Saate ek getirilmez ("09:00'dan"): doğru ek saate göre değişir ("16:28'den").
# Kullanım: kesinti_metni <baş> <son> <saniye>
kesinti_metni() {
    local bas="$1" bit="$2" sure="$3"
    [[ -n "$bas" ]] || { echo "-"; return; }
    if [[ "$bit" == "sürüyor" ]]; then
        # Tek ölçümde kesinti başladıysa süresi henüz bilinmez
        if (( sure == 0 )); then
            echo "$(kisa_tarih "$bas") → sürüyor (son ölçüm)"
        else
            echo "$(kisa_tarih "$bas") → sürüyor ($(sure_metni "$sure"))"
        fi
    elif [[ "${bit:0:10}" == "${bas:0:10}" ]]; then
        # Aynı gün bittiyse bitiş için yalnızca saat yazılır
        echo "$(kisa_tarih "$bas") → ${bit:11:5} ($(sure_metni "$sure"))"
    else
        echo "$(kisa_tarih "$bas") → $(kisa_tarih "$bit") ($(sure_metni "$sure"))"
    fi
}

# Geçmiş özetini tablo olarak yazar (CLI ve TUI).
# Kullanım: gecmis_ozeti [gün]   (varsayılan 7)
gecmis_ozeti() {
    local gun="${1:-7}" veri ad yuzde olcum ort sayi bas bit sure rapor_sayisi

    if ! sayi_mi "$gun"; then
        hata_ver "Gün sayısı pozitif bir tam sayı olmalı: '$gun'" "$KOD_HATALI_GIRDI"
    fi

    veri="$(gecmis_verisi "$gun")"
    if [[ -z "$veri" ]]; then
        echo "Son $gun günde kayıtlı ölçüm yok."
        echo "Geçmiş, her rapor üretildiğinde dolar: ./agtani.sh --rapor ya da --cron-ekle ile otomatik rapor."
        return 0
    fi

    # Aynı rapordaki ölçümlerin zaman damgası aynıdır; farklı damga sayısı rapor sayısıdır
    rapor_sayisi="$(awk -F, -v sinir="$(( $(date +%s) - gun * 86400 ))" \
                        'NR > 1 && $2 >= sinir && !($2 in z) { z[$2] = 1; n++ } END { print n + 0 }' "$GECMIS_DOSYASI")"
    echo "Erişim geçmişi: son $gun gün, $rapor_sayisi rapor ($GECMIS_DOSYASI)"
    echo
    # Başlık elle hizalanır: printf genişliği baytla sayar, "ERİŞİM" gibi Türkçe harfli
    # sözcükler 2 baytlık harfler yüzünden kayardı
    # Adres sütunu yok: tablo TUI penceresine de sığsın (adresler --kontrol'de görünür)
    echo "SUNUCU           ERİŞİM  ÖLÇÜM  ORT. PING KESİNTİ  SON KESİNTİ"
    while IFS=$'\t' read -r ad _ yuzde olcum ort sayi bas bit sure; do
        [[ "$ort" != "-" ]] && ort+=" ms"
        printf '%-14s %7s%% %6s %10s %7s  %s\n' "$ad" "$yuzde" "$olcum" "$ort" "$sayi" \
            "$(kesinti_metni "$bas" "$bit" "$sure")"
    done <<< "$veri"
    echo
    echo "ERİŞİM: sorunsuz ölçümlerin oranı · KESİNTİ: art arda başarısız ölçüm dizisi sayısı"
    log_yaz "BILGI" "Erişim geçmişi görüntülendi (son $gun gün)"
}
