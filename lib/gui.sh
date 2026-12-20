#!/usr/bin/env bash
# =============================================================================
# lib/gui.sh
# Zenity ile grafik arayüz. İşlemler lib/islevler.sh'deki fonksiyonlarla
# yapılır; burada yalnızca pencereler vardır.
# Zenity'nin GTK uyarıları ekranı kirletmesin diye 2>/dev/null kullanılır.
# =============================================================================

GUI_BASLIK="Yedekçi"

gui_bilgi() {
    zenity --info --title="$GUI_BASLIK" --width=460 --no-markup --text="$1" 2>/dev/null
}

gui_hata() {
    zenity --error --title="$GUI_BASLIK" --width=460 --no-markup --text="$1" 2>/dev/null
}

gui_onay() {
    zenity --question --title="$GUI_BASLIK" --width=460 --no-markup --text="$1" 2>/dev/null
}

# Uzun metni kaydırılabilir pencerede gösterir
gui_metin_goster() {
    printf '%s\n' "$1" | zenity --text-info --title="${2:-$GUI_BASLIK}" \
        --width=780 --height=520 --font="Monospace 10" 2>/dev/null
}

# -----------------------------------------------------------------------------
# gui_bekle MESAJ ÇIKTI_DOSYASI KOMUT [ARGÜMANLAR...]
#   Komutu arka planda çalıştırır, bitene kadar ilerleme penceresi gösterir.
#   Komutun çıktısı ÇIKTI_DOSYASI'na yazılır, çıkış kodu döndürülür.
# -----------------------------------------------------------------------------
gui_bekle() {
    local mesaj="$1" cikti="$2"
    shift 2
    local pid

    "$@" >"$cikti" 2>&1 &
    pid=$!
    (
        while kill -0 "$pid" 2>/dev/null; do
            echo "# $mesaj"
            sleep 0.5
        done
        echo "100"
    ) | zenity --progress --pulsate --auto-close --no-cancel \
        --title="$GUI_BASLIK" --width=400 --text="$mesaj" 2>/dev/null
    wait "$pid"
}

# -----------------------------------------------------------------------------
# gui_yedek_sec MESAJ
#   Yedekleri tabloda gösterir, seçilenin tam yolunu yazar.
#   Yedek yoksa 2, vazgeçilirse 1 döner.
# -----------------------------------------------------------------------------
gui_yedek_sec() {
    local -a yedekler satirlar=()
    local yedek secim
    mapfile -t yedekler < <(yedek_dosyalari)
    if (( ${#yedekler[@]} == 0 )); then
        gui_bilgi "Yedek dizininde hiç yedek yok:
$YEDEK_DIZINI"
        return 2
    fi

    for yedek in "${yedekler[@]}"; do
        satirlar+=("$yedek" "$(kaynak_adi "$yedek")" "$(yedek_tarihi "$yedek")" "$(dosya_boyutu "$yedek")")
    done

    secim=$(zenity --list --title="$GUI_BASLIK" --text="$1" --width=700 --height=450 \
        --column="Yol" --column="Kaynak" --column="Tarih" --column="Boyut" \
        --hide-column=1 --print-column=1 "${satirlar[@]}" 2>/dev/null) || return 1
    [[ -n "$secim" ]] || return 1
    echo "${secim%%|*}"
}

gui_yedek_al() {
    local -a satirlar=() secilenler=() dizinler=()
    local dizin cikti ek gecici sonuc rc

    for dizin in "${KAYNAK_DIZINLER[@]}"; do
        satirlar+=(TRUE "$dizin")
    done
    satirlar+=(FALSE "Başka bir dizin seç...")

    cikti=$(zenity --list --checklist --title="$GUI_BASLIK" \
        --text="Yedeklenecek dizinleri işaretleyin" --width=560 --height=380 \
        --column="Seç" --column="Dizin" --separator=$'\n' "${satirlar[@]}" 2>/dev/null) || return
    mapfile -t secilenler <<< "$cikti"

    for dizin in "${secilenler[@]}"; do
        if [[ "$dizin" == "Başka bir dizin seç..." ]]; then
            ek=$(zenity --file-selection --directory --multiple --separator=$'\n' \
                --title="Yedeklenecek dizinleri seçin" 2>/dev/null) || continue
            mapfile -t -O "${#dizinler[@]}" dizinler <<< "$ek"
        elif [[ -n "$dizin" ]]; then
            dizinler+=("$dizin")
        fi
    done

    if (( ${#dizinler[@]} == 0 )); then
        gui_bilgi "Hiç dizin seçilmedi."
        return
    fi

    gecici="$(mktemp)" || return
    gui_bekle "Yedek alınıyor..." "$gecici" yedek_al "${dizinler[@]}"
    rc=$?
    sonuc="$(cat -- "$gecici")"

    if [[ "$OTOMATIK_TEMIZLIK" == "evet" ]]; then
        sonuc+=$'\n\nEski yedek temizliği:\n'"$(eski_yedekleri_sil 2>&1)"
    fi
    rm -f -- "$gecici"

    if (( rc == 0 )); then
        gui_metin_goster "Yedekleme başarılı.

$sonuc" "Yedekleme sonucu"
    else
        gui_metin_goster "Yedeklemede hata oluştu.

$sonuc" "Yedekleme sonucu"
    fi
}

gui_listele() {
    gui_metin_goster "$(yedekleri_listele 2>&1)" "Yedekler - $YEDEK_DIZINI"
}

gui_icerik() {
    local dosya
    dosya="$(gui_yedek_sec "İçeriği gösterilecek yedeği seçin")" || return
    gui_metin_goster "$(yedek_icerigi "$dosya" 2>&1)" "$(basename "$dosya")"
}

gui_geri_yukle() {
    local dosya hedef varsayilan zorla="hayir" gecici sonuc
    dosya="$(gui_yedek_sec "Geri yüklenecek yedeği seçin")" || return

    varsayilan="$GERI_YUKLEME_DIZINI/$(basename "$dosya" | sed -E 's/\.tar\.(gz|xz|bz2)$//')"
    hedef=$(zenity --entry --title="$GUI_BASLIK" --width=560 \
        --text="Yedek hangi dizine açılsın?" --entry-text="$varsayilan" 2>/dev/null) || return
    if [[ -z "$hedef" ]]; then
        gui_hata "Hedef dizin boş olamaz."
        return
    fi

    if dizin_dolu_mu "$hedef"; then
        gui_onay "Hedef dizin boş değil:
$hedef

Aynı adlı dosyaların üzerine yazılacak. Devam edilsin mi?" || return
        zorla="evet"
    fi

    gecici="$(mktemp)" || return
    if gui_bekle "Geri yükleniyor..." "$gecici" geri_yukle "$dosya" "$hedef" "$zorla"; then
        gui_bilgi "Geri yükleme tamamlandı:
$(cat -- "$gecici")"
    else
        sonuc="$(cat -- "$gecici")"
        gui_hata "Geri yükleme başarısız.

$sonuc"
    fi
    rm -f -- "$gecici"
}

gui_dogrula() {
    local dosya gecici
    dosya="$(gui_yedek_sec "Doğrulanacak yedeği seçin")" || return
    gecici="$(mktemp)" || return
    if gui_bekle "Arşiv kontrol ediliyor..." "$gecici" yedek_dogrula "$dosya"; then
        gui_bilgi "$(cat -- "$gecici")"
    else
        gui_hata "$(cat -- "$gecici")"
    fi
    rm -f -- "$gecici"
}

gui_temizle() {
    local -a eskiler
    mapfile -t eskiler < <(eski_yedekleri_bul)
    if (( ${#eskiler[@]} == 0 )); then
        gui_bilgi "Silinecek eski yedek yok.
Kaynak başına en fazla $SAKLANACAK_YEDEK yedek tutuluyor."
        return
    fi
    gui_onay "Aşağıdaki ${#eskiler[@]} yedek silinecek:

$(printf '  %s\n' "${eskiler[@]##*/}")

Onaylıyor musunuz?" || return
    gui_metin_goster "$(eski_yedekleri_sil 2>&1)" "Temizlik sonucu"
}

gui_rapor() {
    local rapor
    if rapor="$(rapor_uret 2>/dev/null)"; then
        zenity --text-info --title="Rapor: $rapor" --filename="$rapor" \
            --width=780 --height=560 --font="Monospace 10" 2>/dev/null
    else
        gui_hata "Rapor oluşturulamadı. Ayrıntılar için log dosyasına bakın:
$LOG_DOSYASI"
    fi
}

gui_cron() {
    local secim zaman
    secim=$(zenity --list --title="$GUI_BASLIK" --text="Zamanlanmış yedekleme (cron)" \
        --width=420 --height=260 --column="Kod" --column="İşlem" \
        --hide-column=1 --print-column=1 \
        durum "Durumu göster" \
        ekle "Zamanlanmış görev ekle / değiştir" \
        kaldir "Zamanlanmış görevi kaldır" 2>/dev/null) || return

    case "${secim%%|*}" in
        durum)
            gui_bilgi "$(cron_durumu 2>&1)"
            ;;
        ekle)
            zaman=$(zenity --entry --title="$GUI_BASLIK" --width=480 \
                --text="Cron zamanı (dakika saat gün ay haftanın-günü)
Örnek: 0 2 * * *  = her gece 02:00" \
                --entry-text="$CRON_ZAMANI" 2>/dev/null) || return
            if cron_ekle "$zaman" >/dev/null 2>&1; then
                gui_bilgi "Zamanlanmış görev eklendi: $zaman"
            else
                gui_hata "Görev eklenemedi. Zaman ifadesini kontrol edin: '$zaman'"
            fi
            ;;
        kaldir)
            gui_onay "Zamanlanmış yedekleme kaldırılsın mı?" || return
            gui_bilgi "$(cron_kaldir 2>&1)"
            ;;
    esac
}

# -----------------------------------------------------------------------------
# gui_baslat - Ana menü döngüsü
# -----------------------------------------------------------------------------
gui_baslat() {
    local secim
    log_yaz BILGI "GUI kipi başlatıldı"

    while true; do
        secim=$(zenity --list --title="$GUI_BASLIK $SURUM" \
            --text="Yedek dizini: $YEDEK_DIZINI" --width=440 --height=470 \
            --column="Kod" --column="İşlem" --hide-column=1 --print-column=1 \
            --ok-label="Seç" --cancel-label="Çıkış" \
            yedek   "Yedek al" \
            liste   "Yedekleri listele" \
            icerik  "Yedeğin içeriğini göster" \
            geri    "Geri yükle" \
            dogrula "Yedeği doğrula" \
            temizle "Eski yedekleri temizle" \
            rapor   "Rapor üret" \
            cron    "Zamanlanmış yedekleme (cron)" \
            ayar    "Ayarları göster" 2>/dev/null) || break

        case "${secim%%|*}" in
            yedek)   gui_yedek_al ;;
            liste)   gui_listele ;;
            icerik)  gui_icerik ;;
            geri)    gui_geri_yukle ;;
            dogrula) gui_dogrula ;;
            temizle) gui_temizle ;;
            rapor)   gui_rapor ;;
            cron)    gui_cron ;;
            ayar)    gui_metin_goster "$(ayarlari_goster)" "Ayarlar" ;;
            "")      gui_bilgi "Lütfen listeden bir işlem seçin." ;;
        esac
    done

    log_yaz BILGI "GUI kipi kapatıldı"
}
