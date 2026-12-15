#!/usr/bin/env bash
#
# Rapor üretimi: ağ bilgileri ve sunucu kontrol sonuçlarını tarihli bir dosyaya yazar.
# Cron bu dosyadaki rapor_olustur fonksiyonunu çalıştırır.

# Sonuç satırlarından (stdin) sunucu başına tek satırlık özet çıkarır.
# Bir sunucunun bir kontrolü bile başarısızsa sunucu BAŞARISIZ sayılır ve
# başarısız kontroller parantez içinde listelenir. Başarısız kontrolü yoksa ama ping
# yavaşsa YAVAŞ, web kontrolünde uyarı varsa (yavaş yanıt, bitmek üzere olan sertifika)
# UYARI sayılır. İkisi de erişilebilir sayılır.
sunucu_ozeti() {
    awk -F'\t' '
        # Sunucuları listedeki sırayla tutmak için ilk görülme sırası
        !($1 in durum) { sira[++adet] = $1; durum[$1] = "BAŞARILI"; adres[$1] = $2 }
        $4 == "BASARISIZ" {
            durum[$1] = "BAŞARISIZ"
            hatalar[$1] = (hatalar[$1] == "" ? $3 : hatalar[$1] ", " $3)
        }
        $4 == "YAVAS" && durum[$1] == "BAŞARILI" {
            durum[$1] = "YAVAŞ"
            # Ayrıntıdaki "min/ort/maks 20.1/312.4/400.2 ms" kısmından ortalamayı (2. sayı) al
            if (match($5, /[0-9.]+\/[0-9.]+\/[0-9.]+/)) {
                split(substr($5, RSTART, RLENGTH), g, "/")
                yavaslik[$1] = "PING ort. " g[2] " ms"
            }
        }
        $4 == "UYARI" && durum[$1] == "BAŞARILI" {
            durum[$1] = "UYARI"
            # "SSL bitişine 9 gün" ya da "HTTPS yavaş yanıt"
            if ($3 == "SSL" && match($5, /^-?[0-9]+ gün/)) neden[$1] = "SSL bitişine " substr($5, RSTART, RLENGTH)
            else if ($3 == "PING") neden[$1] = "ping engelli"
            else neden[$1] = $3 " yavaş yanıt"
        }
        END {
            for (i = 1; i <= adet; i++) {
                ad = sira[i]
                if (durum[ad] == "BAŞARISIZ") { ek = " (" hatalar[ad] ")"; basarisiz++ }
                else if (durum[ad] == "YAVAŞ") { ek = " (" yavaslik[ad] ")"; basarili++; yavas++ }
                else if (durum[ad] == "UYARI") { ek = " (" neden[ad] ")"; basarili++; uyari++ }
                else { ek = ""; basarili++ }
                printf "  %-14s %-22s %s%s\n", ad, adres[ad], durum[ad], ek
            }
            printf "\n  %d sunucudan %d tanesi erişilebilir, %d tanesinde sorun var.\n",
                   adet, basarili, basarisiz
            if (yavas) printf "  Erişilebilenlerden %d tanesi yavaş (ortalama ping eşiği aşıyor).\n", yavas
            if (uyari) printf "  Erişilebilenlerden %d tanesinde uyarı var (ping engelli, yavaş web yanıtı ya da bitmek üzere olan sertifika).\n", uyari
        }'
}

# --- Önceki raporla karşılaştırma -------------------------------------------

# Sunucu özeti satırlarından (stdin) "ad<TAB>durum" satırları çıkarır.
# Özet satırı: "  pardus         pardus.org.tr          BAŞARISIZ (PING)"
# Durum, ad ve adres alanları atıldıktan sonra kalan kısımdır. YAVAŞ sunucuların gecikmesi ve
# UYARI'daki kalan gün her raporda değiştiği için karşılaştırmada yalnızca "YAVAŞ"/"UYARI" kullanılır.
ozet_satirlari() {
    awk '$3 ~ /^(BAŞARI|YAVAŞ|UYARI)/ { ad = $1; $1 = ""; $2 = ""; sub(/^ +/, ""); sub(/^YAVAŞ .*/, "YAVAŞ"); sub(/^UYARI .*/, "UYARI"); print ad "\t" $0 }'
}

# Bir rapor dosyasının "Sunucu Özeti" bölümünü "ad<TAB>durum" satırları olarak yazar.
rapor_ozetini_oku() {
    awk '/^== Sunucu Özeti ==/ { bolum = 1; next }
         /^== /                 { bolum = 0 }
         bolum' "$1" | ozet_satirlari
}

# İki özeti ("ad<TAB>durum" satırları içeren dosyalar) karşılaştırıp değişiklikleri yazar.
# Çıktı: "ad: ESKİ → YENİ", "ad: listeye eklendi (DURUM)", "ad: listeden çıkarıldı"
# Kullanım: ozetleri_karsilastir <eski> <yeni>
ozetleri_karsilastir() {
    awk -F'\t' '
        NR == FNR { eski[$1] = $2; next }
        {
            if (!($1 in eski))      print $1 ": listeye eklendi (" $2 ")"
            else if (eski[$1] != $2) print $1 ": " eski[$1] " → " $2
            delete eski[$1]
        }
        END { for (ad in eski) print ad ": listeden çıkarıldı" }' "$1" "$2"
}

# Verilen rapordan bir önceki raporun yolunu yazar (yoksa boş).
# Dosya adları rapor-YYYYMMDD-HHMMSS.txt olduğu için ada göre sıralamak tarihe göre sıralamaktır.
onceki_rapor() {
    local dosya
    dosya="$(printf '%s\n' "$RAPOR_DIZINI"/rapor-*.txt | grep -vxF "$1" | sort | tail -n 1)"
    if [[ -f "$dosya" && "$dosya" < "$1" ]]; then
        echo "$dosya"
    fi
}

# Rapor dosyasındaki değişiklik satırlarını ("  - " ile başlayanlar) önek olmadan yazar.
rapor_degisiklikleri() {
    awk '/^== Önceki Rapora Göre Değişiklikler ==/ { bolum = 1; next }
         /^== /                                    { bolum = 0 }
         bolum && /^  - / { sub(/^  - /, ""); print }' "$1"
}

# Rapordaki değişiklikleri masaüstü bildirimi olarak gönderir (BILDIRIM=evet ise).
# Bir sunucu başarısız olduysa hata simgesi, yalnızca düzelme varsa normal simge kullanılır.
degisiklik_bildirimi() {
    local degisiklikler simge="network-idle"
    [[ "$BILDIRIM" == "evet" ]] || return 0
    degisiklikler="$(rapor_degisiklikleri "$1")"
    [[ -n "$degisiklikler" ]] || return 0

    grep -q '→ BAŞARISIZ\|eklendi (BAŞARISIZ' <<< "$degisiklikler" && simge="network-error"
    # Bildirim kutusu küçük olduğu için en fazla 5 değişiklik gösterilir
    if masaustu_bildirimi "Sunucu durumu değişti" "$(head -n 5 <<< "$degisiklikler")" "$simge"; then
        log_yaz "BILGI" "Değişiklik bildirimi gönderildi ($(wc -l <<< "$degisiklikler") değişiklik)"
    fi
}

# Rapor dosyasını oluşturur ve yolunu stdout'a yazar.
# Çıkış kodu: 0 bütün kontroller başarılı, 1 en az biri başarısız, 2+ dosya ya da dizin hatası.
# Kullanım: rapor_olustur [sunucu_listesi]
rapor_olustur() {
    local liste="${1:-$SUNUCU_LISTESI}"
    local rapor_dosyasi sonuclar kod ozet onceki degisiklikler satir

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

    # Özet önce hesaplanır: hem rapora yazılır hem önceki raporun özetiyle karşılaştırılır
    ozet="$(sunucu_ozeti <<< "$sonuclar")"
    onceki="$(onceki_rapor "$rapor_dosyasi")"
    if [[ -n "$onceki" ]]; then
        degisiklikler="$(ozetleri_karsilastir <(rapor_ozetini_oku "$onceki") <(ozet_satirlari <<< "$ozet"))"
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
        echo "$ozet"
        echo
        echo "== Önceki Rapora Göre Değişiklikler =="
        if [[ -z "$onceki" ]]; then
            echo "  (ilk rapor, karşılaştırılacak önceki rapor yok)"
        else
            echo "  Önceki rapor: $(basename "$onceki")"
            if [[ -z "$degisiklikler" ]]; then
                echo "  Değişiklik yok."
            else
                while IFS= read -r satir; do
                    echo "  - $satir"
                done <<< "$degisiklikler"
            fi
        fi
        echo
        echo "== Sunucu Kontrolleri (ayrıntılı) =="
        kontrol_sonuclarini_goster <<< "$sonuclar"
    } > "$rapor_dosyasi" 2>> "$LOG_DOSYASI"

    if [[ ! -s "$rapor_dosyasi" ]]; then
        uyari_ver "Rapor dosyası yazılamadı: $rapor_dosyasi"
        return "$KOD_YETKI_YOK"
    fi

    log_yaz "BILGI" "Rapor oluşturuldu: $rapor_dosyasi"
    # Erişim geçmişine ekle (yazılamazsa uyarı verilir, rapor yine geçerli)
    gecmise_ekle <<< "$sonuclar"
    echo "$rapor_dosyasi"
    return "$kod"
}
