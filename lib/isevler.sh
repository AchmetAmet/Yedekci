#!/usr/bin/env bash
# =============================================================================
# lib/islevler.sh
# Aracın asıl işini yapan fonksiyonlar. GUI, TUI ve CLI kipleri yalnızca bu
# fonksiyonları çağırır; hiçbir işlem arayüz dosyalarında tekrar yazılmaz.
# Fonksiyonlar sonuçlarını stdout'a, hatalarını stderr'e ve log dosyasına yazar.
# =============================================================================

# Yedek dosya adı biçimi: <kaynak>_<YYYY-AA-GG>_<SS-DD-ss>.tar.<gz|xz|bz2>
# Bu düzenli ifade, yedek dosyalarını tanımak ve adlarını ayrıştırmak için kullanılır.
YEDEK_DESENI='_[0-9]{4}-[0-9]{2}-[0-9]{2}_[0-9]{2}-[0-9]{2}-[0-9]{2}\.tar\.(gz|xz|bz2)$'

# Crontab'a eklenen satırı tanımak için kullanılan işaret
CRON_ISARETI="# YEDEKCI-OTOMATIK"

# =============================================================================
# Küçük yardımcılar
# =============================================================================

# Ayardaki sıkıştırma biçimine karşılık gelen tar seçeneği
sikistirma_bayragi() {
    case "$SIKISTIRMA" in
        gz)  echo "z" ;;
        xz)  echo "J" ;;
        bz2) echo "j" ;;
    esac
}

# Bayt sayısını okunabilir biçime çevirir (1536 -> 1.5KB)
insan_boyutu() {
    numfmt --to=iec --suffix=B "${1:-0}"
}

# Dosyanın okunabilir boyutu
dosya_boyutu() {
    insan_boyutu "$(stat -c %s -- "$1" 2>/dev/null || echo 0)"
}

# Yedek adından tarihi çıkarır: Belgeler_2026-12-20_14-05-00.tar.gz -> 20.12.2026 14:05:00
yedek_tarihi() {
    basename "$1" | sed -E 's/.*_([0-9]{4})-([0-9]{2})-([0-9]{2})_([0-9]{2})-([0-9]{2})-([0-9]{2})\.tar\..*/\3.\2.\1 \4:\5:\6/'
}

# Yedek adından kaynak dizin adını çıkarır: Belgeler_2026-...tar.gz -> Belgeler
kaynak_adi() {
    basename "$1" | sed -E "s/${YEDEK_DESENI}//"
}

# Yedek dizinindeki dolu yüzdesini sayı olarak verir (ör. 42)
disk_doluluk() {
    df --output=pcent -- "$YEDEK_DIZINI" 2>/dev/null | tail -n 1 | tr -dc '0-9'
}

# Sadece dosya adı verildiyse yedek dizinindeki tam yola çevirir
yedek_yolu_coz() {
    local dosya="$1"
    if [[ -n "$dosya" && "$dosya" != */* ]]; then
        dosya="$YEDEK_DIZINI/$dosya"
    fi
    echo "$dosya"
}

# -----------------------------------------------------------------------------
# yedek_dosyasi_kontrol DOSYA
#   Dosya var mı, okunabiliyor mu ve Yedekçi'nin oluşturduğu bir yedek mi?
# -----------------------------------------------------------------------------
yedek_dosyasi_kontrol() {
    local dosya="$1"
    if [[ -z "$dosya" ]]; then
        hata_ver "Yedek dosyası belirtilmedi."
        return 1
    fi
    if [[ ! -f "$dosya" ]]; then
        hata_ver "Yedek dosyası bulunamadı: $dosya"
        return 1
    fi
    if [[ ! -r "$dosya" ]]; then
        hata_ver "Yedek dosyasını okuma yetkiniz yok: $dosya"
        return 1
    fi
    if ! basename "$dosya" | grep -Eq -- "$YEDEK_DESENI"; then
        hata_ver "Bu dosya Yedekçi ile alınmış bir yedek değil: $dosya"
        return 1
    fi
    return 0
}

# -----------------------------------------------------------------------------
# yedek_dosyalari
#   Yedek dizinindeki yedekleri yeniden eskiye doğru, tam yollarıyla listeler.
#   find | sort | cut | grep -> 4 komutluk pipe zinciri
# -----------------------------------------------------------------------------
yedek_dosyalari() {
    find "$YEDEK_DIZINI" -maxdepth 1 -type f -name '*.tar.*' -printf '%T@\t%p\n' 2>>"$LOG_DOSYASI" \
        | sort -t $'\t' -k1,1 -rn \
        | cut -f2- \
        | grep -E -- "/[^/]+${YEDEK_DESENI}"
}

# =============================================================================
# Yedek alma
# =============================================================================

# -----------------------------------------------------------------------------
# yedek_al [DİZİN...]
#   Her dizin için tarihli, sıkıştırılmış ayrı bir tar arşivi oluşturur.
#   Dizin verilmezse ayar dosyasındaki KAYNAK_DIZINLER kullanılır.
#   Oluşan arşivlerin yollarını stdout'a yazar.
#   Dönüş: hepsi başarılıysa 0, en az biri başarısızsa 1
# -----------------------------------------------------------------------------
yedek_al() {
    local -a dizinler=("$@")
    local -a tar_secenekleri
    local zaman bayrak dizin tam_yol ust kaynak ad arsiv rc
    local basarili=0 basarisiz=0

    if (( ${#dizinler[@]} == 0 )); then
        dizinler=("${KAYNAK_DIZINLER[@]}")
    fi
    if (( ${#dizinler[@]} == 0 )); then
        hata_ver "Yedeklenecek dizin yok. Ayar dosyasındaki KAYNAK_DIZINLER dizisini doldurun."
        return 1
    fi
    dizin_yazilabilir_mi "$YEDEK_DIZINI" || return 1

    zaman="$(date '+%Y-%m-%d_%H-%M-%S')"
    bayrak="$(sikistirma_bayragi)"

    for dizin in "${dizinler[@]}"; do
        tam_yol="$(readlink -m -- "$dizin")"

        if ! dizin_okunabilir_mi "$tam_yol"; then
            basarisiz=$((basarisiz + 1))
            continue
        fi
        if [[ "$tam_yol" == "/" ]]; then
            hata_ver "Kök dizin (/) bu araçla yedeklenemez."
            basarisiz=$((basarisiz + 1))
            continue
        fi
        if [[ "$tam_yol" == "$YEDEK_DIZINI" || "$tam_yol" == "$YEDEK_DIZINI"/* ]]; then
            hata_ver "Yedek dizininin kendisi yedeklenemez: $tam_yol"
            basarisiz=$((basarisiz + 1))
            continue
        fi

        ust="$(dirname "$tam_yol")"
        kaynak="$(basename "$tam_yol")"
        # Dosya adında boşluk kalmasın diye boşluklar '-' ile değiştirilir
        ad="$(printf '%s' "$kaynak" | sed -E 's/[[:space:]]+/-/g')"
        arsiv="$YEDEK_DIZINI/${ad}_${zaman}.tar.$SIKISTIRMA"

        if [[ -e "$arsiv" ]]; then
            hata_ver "Aynı adlı yedek zaten var: $arsiv (aynı adlı iki dizin aynı anda yedeklenemez)"
            basarisiz=$((basarisiz + 1))
            continue
        fi

        # Yedek dizini kaynak dizinin içindeyse arşive girmesin
        tar_secenekleri=()
        if [[ "$YEDEK_DIZINI" == "$tam_yol"/* ]]; then
            tar_secenekleri+=("--exclude=${YEDEK_DIZINI#"${ust%/}"/}")
        fi

        log_yaz BILGI "Yedek alınıyor: $tam_yol -> $arsiv"
        tar -c"${bayrak}"f "$arsiv" "${tar_secenekleri[@]}" -C "$ust" -- "$kaynak" 2>>"$LOG_DOSYASI"
        rc=$?

        # tar çıkış kodu 1: dosya okunurken değişti, 2: bazı dosyalar okunamadı.
        # Arşiv yine de açılabiliyorsa yedeği uyarıyla kabul ederiz.
        if (( rc == 0 )); then
            log_yaz BILGI "Yedek tamamlandı: $arsiv ($(dosya_boyutu "$arsiv"))"
            echo "$arsiv"
            basarili=$((basarili + 1))
        elif [[ -s "$arsiv" ]] && tar -tf "$arsiv" >/dev/null 2>&1; then
            uyari_ver "Yedek alındı ama bazı dosyalar okunamadı: $arsiv (ayrıntılar log dosyasında)"
            echo "$arsiv"
            basarili=$((basarili + 1))
        else
            hata_ver "Yedek alınamadı: $tam_yol (tar çıkış kodu: $rc, disk dolu olabilir)"
            rm -f -- "$arsiv"
            basarisiz=$((basarisiz + 1))
        fi
    done

    log_yaz BILGI "Yedekleme bitti: $basarili başarılı, $basarisiz başarısız"
    (( basarisiz == 0 ))
}

# =============================================================================
# Listeleme, içerik ve doğrulama
# =============================================================================

# -----------------------------------------------------------------------------
# yedekleri_listele
#   Yedekleri tablo hâlinde yazar.
# -----------------------------------------------------------------------------
yedekleri_listele() {
    local -a yedekler
    local yedek
    mapfile -t yedekler < <(yedek_dosyalari)

    if (( ${#yedekler[@]} == 0 )); then
        echo "Yedek dizininde ($YEDEK_DIZINI) hiç yedek yok."
        return 0
    fi

    printf '%-45s  %-19s  %8s\n' "YEDEK" "TARIH" "BOYUT"
    for yedek in "${yedekler[@]}"; do
        printf '%-45s  %-19s  %8s\n' "$(basename "$yedek")" "$(yedek_tarihi "$yedek")" "$(dosya_boyutu "$yedek")"
    done
    echo "Toplam: ${#yedekler[@]} yedek"
}

# -----------------------------------------------------------------------------
# yedek_icerigi DOSYA
#   Yedeğin içindeki dosyaları izin, sahip ve boyutlarıyla listeler.
# -----------------------------------------------------------------------------
yedek_icerigi() {
    local dosya="$1"
    yedek_dosyasi_kontrol "$dosya" || return 1
    if ! tar -tvf "$dosya" 2>>"$LOG_DOSYASI"; then
        hata_ver "Yedek içeriği okunamadı (dosya bozuk olabilir): $dosya"
        return 1
    fi
    log_yaz BILGI "Yedek içeriği listelendi: $dosya"
}

# -----------------------------------------------------------------------------
# yedek_dogrula DOSYA
#   Arşivin baştan sona açılabildiğini kontrol eder.
# -----------------------------------------------------------------------------
yedek_dogrula() {
    local dosya="$1" adet
    yedek_dosyasi_kontrol "$dosya" || return 1

    if adet=$(tar -tf "$dosya" 2>>"$LOG_DOSYASI" | wc -l) && (( adet > 0 )); then
        log_yaz BILGI "Yedek doğrulandı: $dosya ($adet öğe)"
        echo "SAĞLAM: $(basename "$dosya") ($adet öğe, $(dosya_boyutu "$dosya"))"
        return 0
    fi
    hata_ver "BOZUK: $(basename "$dosya") arşivi açılamadı."
    return 1
}

# =============================================================================
# Geri yükleme
# =============================================================================

# -----------------------------------------------------------------------------
# geri_yukle DOSYA [HEDEF] [evet|hayir]
#   Yedeği HEDEF dizinine açar. HEDEF verilmezse GERI_YUKLEME_DIZINI altına
#   yedeğin adıyla bir dizin açılır. Hedef doluysa 3. parametre "evet"
#   olmadıkça dosyaların üzerine yazılmaz.
# -----------------------------------------------------------------------------
geri_yukle() {
    local dosya="$1" hedef="${2:-}" zorla="${3:-hayir}"
    yedek_dosyasi_kontrol "$dosya" || return 1

    if [[ -z "$hedef" ]]; then
        hedef="$GERI_YUKLEME_DIZINI/$(basename "$dosya" | sed -E 's/\.tar\.(gz|xz|bz2)$//')"
    fi

    if dizin_dolu_mu "$hedef" && [[ "$zorla" != "evet" ]]; then
        hata_ver "Hedef dizin boş değil: $hedef. Üzerine yazmak için onay gerekir (CLI: --zorla)."
        return 1
    fi
    if ! mkdir -p -- "$hedef" 2>>"$LOG_DOSYASI"; then
        hata_ver "Hedef dizin oluşturulamadı: $hedef (yetkiniz olmayabilir)"
        return 1
    fi
    dizin_yazilabilir_mi "$hedef" || return 1

    log_yaz BILGI "Geri yükleme başladı: $dosya -> $hedef"
    if tar -xf "$dosya" -C "$hedef" 2>>"$LOG_DOSYASI"; then
        log_yaz BILGI "Geri yükleme tamamlandı: $hedef"
        echo "$hedef"
        return 0
    fi
    hata_ver "Geri yükleme başarısız: $dosya (ayrıntılar log dosyasında)"
    return 1
}

# =============================================================================
# Eski yedekleri temizleme
# =============================================================================

# -----------------------------------------------------------------------------
# eski_yedekleri_bul
#   Her kaynak dizin için en yeni SAKLANACAK_YEDEK tanesi dışında kalan
#   yedekleri listeler. Kaynak başına sayaç için ilişkisel dizi kullanılır.
# -----------------------------------------------------------------------------
eski_yedekleri_bul() {
    local -A sayac=()
    local dosya ad
    while IFS= read -r dosya; do
        ad="$(kaynak_adi "$dosya")"
        sayac["$ad"]=$(( ${sayac["$ad"]:-0} + 1 ))
        if (( sayac["$ad"] > SAKLANACAK_YEDEK )); then
            echo "$dosya"
        fi
    done < <(yedek_dosyalari)
}

# -----------------------------------------------------------------------------
# eski_yedekleri_sil
#   eski_yedekleri_bul'un bulduğu yedekleri siler.
# -----------------------------------------------------------------------------
eski_yedekleri_sil() {
    local -a silinecekler
    local dosya sonuc=0
    mapfile -t silinecekler < <(eski_yedekleri_bul)

    if (( ${#silinecekler[@]} == 0 )); then
        echo "Silinecek eski yedek yok (kaynak başına en fazla $SAKLANACAK_YEDEK yedek tutuluyor)."
        return 0
    fi
    for dosya in "${silinecekler[@]}"; do
        if rm -f -- "$dosya" 2>>"$LOG_DOSYASI"; then
            log_yaz BILGI "Eski yedek silindi: $dosya"
            echo "Silindi: $(basename "$dosya")"
        else
            hata_ver "Eski yedek silinemedi: $dosya"
            sonuc=1
        fi
    done
    return "$sonuc"
}

# =============================================================================
# Rapor
# =============================================================================

# -----------------------------------------------------------------------------
# rapor_uret
#   Alınan yedekleri, boyutlarını, kaynak bazında özeti ve kalan disk
#   alanını bir metin dosyasına yazar. Rapor dosyasının yolunu stdout'a yazar.
# -----------------------------------------------------------------------------
rapor_uret() {
    local -a yedekler
    local rapor yedek boyut toplam=0 doluluk

    if ! mkdir -p -- "$RAPOR_DIZINI" 2>>"$LOG_DOSYASI"; then
        hata_ver "Rapor dizini oluşturulamadı: $RAPOR_DIZINI"
        return 1
    fi
    rapor="$RAPOR_DIZINI/rapor_$(date '+%Y-%m-%d_%H-%M-%S').txt"
    mapfile -t yedekler < <(yedek_dosyalari)
    doluluk="$(disk_doluluk)"

    {
        echo "=================================================================="
        echo " YEDEKÇİ RAPORU"
        echo "=================================================================="
        echo "Tarih        : $(date '+%d.%m.%Y %H:%M:%S')"
        echo "Bilgisayar   : $(hostname)"
        echo "Kullanıcı    : $(id -un)"
        echo "Yedek dizini : $YEDEK_DIZINI"
        echo
        echo "--- Alınan yedekler (${#yedekler[@]} adet) ---"
        printf '%-45s  %-19s  %8s\n' "YEDEK" "TARIH" "BOYUT"
        for yedek in "${yedekler[@]}"; do
            boyut="$(stat -c %s -- "$yedek")"
            toplam=$((toplam + boyut))
            printf '%-45s  %-19s  %8s\n' "$(basename "$yedek")" "$(yedek_tarihi "$yedek")" "$(insan_boyutu "$boyut")"
        done
        echo
        echo "Toplam yedek boyutu: $(insan_boyutu "$toplam")"
        echo
        echo "--- Kaynak bazında yedek sayısı ---"
        for yedek in "${yedekler[@]}"; do
            kaynak_adi "$yedek"
        done | sort | uniq -c | sort -rn | awk '{ printf "  %-30s %3d yedek\n", $2, $1 }'
        echo
        echo "--- Disk alanı ---"
        df -h -- "$YEDEK_DIZINI" | awk 'NR == 2 {
            printf "Dosya sistemi : %s\nToplam        : %s\nKullanılan    : %s\nBoş           : %s\nDoluluk       : %s\n", $1, $2, $3, $4, $5 }'
        if [[ -n "$doluluk" ]] && (( doluluk >= DISK_UYARI_ESIGI )); then
            echo
            echo "!!! UYARI: Disk doluluğu %$doluluk, eşik %$DISK_UYARI_ESIGI. Eski yedekleri silin."
        fi
        echo
        echo "--- Zamanlama ---"
        cron_durumu
        true
    } > "$rapor" 2>>"$LOG_DOSYASI" || {
        hata_ver "Rapor dosyası yazılamadı: $rapor"
        return 1
    }

    if [[ -n "$doluluk" ]] && (( doluluk >= DISK_UYARI_ESIGI )); then
        uyari_ver "Disk doluluğu %$doluluk (eşik %$DISK_UYARI_ESIGI)"
    fi
    log_yaz BILGI "Rapor oluşturuldu: $rapor"
    echo "$rapor"
}

# =============================================================================
# Cron ile zamanlama
# =============================================================================

# Cron zaman ifadesi geçerli mi? (5 alan ya da @daily gibi kısaltmalar)
cron_zamani_gecerli_mi() {
    local zaman="$1"
    local kisaltma='^@(hourly|daily|weekly|monthly|yearly|reboot)$'
    local bes_alan='^([0-9*/,-]+[[:space:]]+){4}[0-9*/,-]+$'
    [[ "$zaman" =~ $kisaltma || "$zaman" =~ $bes_alan ]]
}

# crontab komutu var mı?
crontab_var_mi() {
    if ! command -v crontab >/dev/null 2>&1; then
        hata_ver "crontab komutu bulunamadı. Kurmak için: sudo apt install cron"
        return 1
    fi
}

# -----------------------------------------------------------------------------
# cron_durumu
#   Aracın crontab'da kayıtlı görevini gösterir. Görev varsa 0 döner.
# -----------------------------------------------------------------------------
cron_durumu() {
    local satir
    satir="$(crontab -l 2>/dev/null | grep -F -- "$CRON_ISARETI")"
    if [[ -n "$satir" ]]; then
        echo "Zamanlanmış görev ETKİN:"
        echo "  $satir"
        return 0
    fi
    echo "Zamanlanmış görev yok."
    return 1
}

# -----------------------------------------------------------------------------
# cron_ekle [ZAMAN]
#   Yedek alıp rapor üreten CLI komutunu crontab'a ekler.
#   Önceki Yedekçi satırı varsa yenisiyle değiştirilir.
# -----------------------------------------------------------------------------
cron_ekle() {
    local zaman="${1:-$CRON_ZAMANI}" satir mevcut
    crontab_var_mi || return 1
    if ! cron_zamani_gecerli_mi "$zaman"; then
        hata_ver "Geçersiz cron zamanı: '$zaman' (örnek: '0 2 * * *' her gece 02:00)"
        return 1
    fi

    satir="$zaman \"$BETIK_YOLU\" --cli --yedek-al --rapor >/dev/null 2>&1 $CRON_ISARETI"
    mevcut="$(crontab -l 2>/dev/null | grep -vF -- "$CRON_ISARETI")"

    if { [[ -n "$mevcut" ]] && printf '%s\n' "$mevcut"; printf '%s\n' "$satir"; } \
        | crontab - 2>>"$LOG_DOSYASI"; then
        log_yaz BILGI "Cron görevi eklendi: $satir"
        echo "Zamanlanmış görev eklendi: $zaman"
        return 0
    fi
    hata_ver "Cron görevi eklenemedi (crontab kullanma izniniz olmayabilir)."
    return 1
}

# -----------------------------------------------------------------------------
# cron_kaldir
#   Yedekçi'nin crontab satırını siler; diğer satırlara dokunmaz.
# -----------------------------------------------------------------------------
cron_kaldir() {
    local mevcut
    crontab_var_mi || return 1
    if ! cron_durumu >/dev/null; then
        echo "Kaldırılacak zamanlanmış görev yok."
        return 0
    fi

    mevcut="$(crontab -l 2>/dev/null | grep -vF -- "$CRON_ISARETI")"
    if [[ -z "$mevcut" ]]; then
        crontab -r 2>>"$LOG_DOSYASI"
    else
        printf '%s\n' "$mevcut" | crontab - 2>>"$LOG_DOSYASI"
    fi || {
        hata_ver "Cron görevi kaldırılamadı."
        return 1
    }
    log_yaz BILGI "Cron görevi kaldırıldı"
    echo "Zamanlanmış görev kaldırıldı."
}
