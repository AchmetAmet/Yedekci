#!/usr/bin/env bash
# =============================================================================
# lib/tui.sh
# whiptail ile terminal arayüzü. İşlemler lib/islevler.sh'deki
# fonksiyonlarla yapılır; burada yalnızca ekranlar vardır.
# Not: whiptail seçimi stderr'e yazar; "3>&1 1>&2 2>&3" ile yakalanır.
# =============================================================================

TUI_BASLIK="Yedekçi - Yedekleme ve Geri Yükleme"

# Kısa mesaj kutusu
tui_mesaj() {
    whiptail --title "$TUI_BASLIK" --msgbox "$1" 12 72
}

# Uzun metni kaydırılabilir pencerede gösterir
tui_metin_goster() {
    local metin="$1" baslik="${2:-$TUI_BASLIK}" gecici
    gecici="$(mktemp)" || return 1
    printf '%s\n' "$metin" > "$gecici"
    whiptail --title "$baslik" --scrolltext --textbox "$gecici" 22 90
    rm -f -- "$gecici"
}

# Evet/hayır sorusu
tui_onay() {
    whiptail --title "$TUI_BASLIK" --yesno "$1" 16 76
}

# -----------------------------------------------------------------------------
# tui_yedek_sec MESAJ
#   Yedeklerden birini seçtirir, seçilenin tam yolunu yazar.
#   Yedek yoksa 2, kullanıcı vazgeçerse 1 döner.
# -----------------------------------------------------------------------------
tui_yedek_sec() {
    local -a yedekler ogeler=()
    local i secim
    mapfile -t yedekler < <(yedek_dosyalari)
    (( ${#yedekler[@]} > 0 )) || return 2

    for i in "${!yedekler[@]}"; do
        ogeler+=("$((i + 1))" "$(basename "${yedekler[$i]}")  [$(dosya_boyutu "${yedekler[$i]}")]")
    done
    secim=$(whiptail --title "$TUI_BASLIK" --menu "$1" 20 78 12 "${ogeler[@]}" 3>&1 1>&2 2>&3) || return 1
    echo "${yedekler[$((secim - 1))]}"
}

# Seçim yapılan ekranlarda ortak kullanılan sarmalayıcı
tui_yedek_sec_veya_uyar() {
    local dosya rc
    dosya="$(tui_yedek_sec "$1")"
    rc=$?
    if (( rc == 2 )); then
        tui_mesaj "Yedek dizininde hiç yedek yok:\n$YEDEK_DIZINI"
    fi
    (( rc == 0 )) && echo "$dosya"
    return "$rc"
}

tui_yedek_al() {
    local -a ogeler=() secilenler=() dizinler=()
    local i cikti ek sonuc

    for i in "${!KAYNAK_DIZINLER[@]}"; do
        ogeler+=("$i" "${KAYNAK_DIZINLER[$i]}" ON)
    done
    ogeler+=("diger" "Listede olmayan bir dizin yaz..." OFF)

    cikti=$(whiptail --title "$TUI_BASLIK" --separate-output --checklist \
        "Yedeklenecek dizinleri seçin (Boşluk: seç, Enter: devam)" 20 78 10 \
        "${ogeler[@]}" 3>&1 1>&2 2>&3) || return
    mapfile -t secilenler <<< "$cikti"

    for i in "${secilenler[@]}"; do
        case "$i" in
            "") ;;
            diger)
                ek=$(whiptail --title "$TUI_BASLIK" --inputbox "Yedeklenecek dizinin yolu:" \
                    10 72 "$HOME/" 3>&1 1>&2 2>&3) && [[ -n "$ek" ]] && dizinler+=("$ek")
                ;;
            *) dizinler+=("${KAYNAK_DIZINLER[$i]}") ;;
        esac
    done

    if (( ${#dizinler[@]} == 0 )); then
        tui_mesaj "Hiç dizin seçilmedi."
        return
    fi

    whiptail --title "$TUI_BASLIK" --infobox "Yedek alınıyor, lütfen bekleyin..." 8 50
    if sonuc="$(yedek_al "${dizinler[@]}" 2>&1)"; then
        sonuc="Yedekleme başarılı."$'\n\n'"$sonuc"
    else
        sonuc="Yedeklemede hata oluştu."$'\n\n'"$sonuc"
    fi
    if [[ "$OTOMATIK_TEMIZLIK" == "evet" ]]; then
        sonuc+=$'\n\nEski yedek temizliği:\n'"$(eski_yedekleri_sil 2>&1)"
    fi
    tui_metin_goster "$sonuc" "Yedekleme sonucu"
}

tui_listele() {
    tui_metin_goster "$(yedekleri_listele 2>&1)" "Yedekler - $YEDEK_DIZINI"
}

tui_icerik() {
    local dosya
    dosya="$(tui_yedek_sec_veya_uyar "İçeriği gösterilecek yedeği seçin")" || return
    tui_metin_goster "$(yedek_icerigi "$dosya" 2>&1)" "$(basename "$dosya")"
}

tui_geri_yukle() {
    local dosya hedef zorla="hayir" sonuc varsayilan
    dosya="$(tui_yedek_sec_veya_uyar "Geri yüklenecek yedeği seçin")" || return

    varsayilan="$GERI_YUKLEME_DIZINI/$(basename "$dosya" | sed -E 's/\.tar\.(gz|xz|bz2)$//')"
    hedef=$(whiptail --title "$TUI_BASLIK" --inputbox "Yedek hangi dizine açılsın?" \
        10 78 "$varsayilan" 3>&1 1>&2 2>&3) || return
    if [[ -z "$hedef" ]]; then
        tui_mesaj "Hedef dizin boş olamaz."
        return
    fi

    if dizin_dolu_mu "$hedef"; then
        tui_onay "Hedef dizin boş değil:\n$hedef\n\nAynı adlı dosyaların üzerine yazılacak. Devam edilsin mi?" || return
        zorla="evet"
    fi

    whiptail --title "$TUI_BASLIK" --infobox "Geri yükleniyor..." 8 50
    if sonuc="$(geri_yukle "$dosya" "$hedef" "$zorla" 2>&1)"; then
        tui_mesaj "Geri yükleme tamamlandı:\n$sonuc"
    else
        tui_metin_goster "Geri yükleme başarısız."$'\n\n'"$sonuc" "Hata"
    fi
}

tui_dogrula() {
    local dosya
    dosya="$(tui_yedek_sec_veya_uyar "Doğrulanacak yedeği seçin")" || return
    whiptail --title "$TUI_BASLIK" --infobox "Arşiv kontrol ediliyor..." 8 50
    tui_mesaj "$(yedek_dogrula "$dosya" 2>&1)"
}

tui_temizle() {
    local -a eskiler
    local liste
    mapfile -t eskiler < <(eski_yedekleri_bul)
    if (( ${#eskiler[@]} == 0 )); then
        tui_mesaj "Silinecek eski yedek yok.\nKaynak başına en fazla $SAKLANACAK_YEDEK yedek tutuluyor."
        return
    fi
    liste="$(printf '  %s\n' "${eskiler[@]##*/}")"
    tui_onay "Aşağıdaki ${#eskiler[@]} yedek silinecek:\n\n$liste\n\nOnaylıyor musunuz?" || return
    tui_metin_goster "$(eski_yedekleri_sil 2>&1)" "Temizlik sonucu"
}

tui_rapor() {
    local rapor
    if rapor="$(rapor_uret 2>/dev/null)"; then
        tui_metin_goster "$(cat -- "$rapor")" "Rapor: $rapor"
    else
        tui_mesaj "Rapor oluşturulamadı. Ayrıntılar için log dosyasına bakın:\n$LOG_DOSYASI"
    fi
}

tui_cron() {
    local secim zaman
    secim=$(whiptail --title "$TUI_BASLIK" --menu "Zamanlanmış yedekleme (cron)" 14 70 4 \
        durum "Durumu göster" \
        ekle  "Zamanlanmış görev ekle / değiştir" \
        kaldir "Zamanlanmış görevi kaldır" 3>&1 1>&2 2>&3) || return

    case "$secim" in
        durum)
            tui_mesaj "$(cron_durumu 2>&1)"
            ;;
        ekle)
            zaman=$(whiptail --title "$TUI_BASLIK" --inputbox \
                "Cron zamanı (dakika saat gün ay haftanın-günü)\nÖrnek: '0 2 * * *' = her gece 02:00" \
                11 72 "$CRON_ZAMANI" 3>&1 1>&2 2>&3) || return
            tui_mesaj "$(cron_ekle "$zaman" 2>&1)"
            ;;
        kaldir)
            tui_onay "Zamanlanmış yedekleme kaldırılsın mı?" || return
            tui_mesaj "$(cron_kaldir 2>&1)"
            ;;
    esac
}

# -----------------------------------------------------------------------------
# tui_baslat - Ana menü döngüsü
# -----------------------------------------------------------------------------
tui_baslat() {
    local secim
    log_yaz BILGI "TUI kipi başlatıldı"

    while true; do
        secim=$(whiptail --title "$TUI_BASLIK" --cancel-button "Çıkış" \
            --menu "Yedek dizini: $YEDEK_DIZINI\n\nBir işlem seçin:" 22 72 10 \
            1 "Yedek al" \
            2 "Yedekleri listele" \
            3 "Yedeğin içeriğini göster" \
            4 "Geri yükle" \
            5 "Yedeği doğrula" \
            6 "Eski yedekleri temizle" \
            7 "Rapor üret" \
            8 "Zamanlanmış yedekleme (cron)" \
            9 "Ayarları göster" \
            0 "Çıkış" 3>&1 1>&2 2>&3) || break

        case "$secim" in
            1) tui_yedek_al ;;
            2) tui_listele ;;
            3) tui_icerik ;;
            4) tui_geri_yukle ;;
            5) tui_dogrula ;;
            6) tui_temizle ;;
            7) tui_rapor ;;
            8) tui_cron ;;
            9) tui_metin_goster "$(ayarlari_goster)" "Ayarlar" ;;
            0) break ;;
        esac
    done

    log_yaz BILGI "TUI kipi kapatıldı"
    clear
}
