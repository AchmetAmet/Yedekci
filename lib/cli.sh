#!/usr/bin/env bash
# =============================================================================
# lib/cli.sh
# Arayüzsüz komut satırı kipi. Cron bu kipi kullanır.
# Parametreler önce okunur, sonra işlemler sabit bir sırayla çalıştırılır:
#   yedek al -> temizle -> rapor  (böylece "--rapor --yedek-al" da doğru çalışır)
# =============================================================================

cli_yardim() {
    cat <<EOF
Yedekçi $SURUM - Pardus için yedekleme ve geri yükleme aracı

KULLANIM
  ./yedekci.sh --gui                 Grafik arayüz (Zenity)
  ./yedekci.sh --tui                 Terminal arayüzü (whiptail)
  ./yedekci.sh [--cli] İŞLEMLER      Arayüzsüz kip

İŞLEMLER
  -y, --yedek-al              Ayar dosyasındaki dizinlerin yedeğini al
  -d, --dizin DİZİN           Bu dizinin yedeğini al (birden çok kez yazılabilir)
  -l, --listele               Yedekleri listele
  -i, --icerik YEDEK          Yedeğin içindeki dosyaları göster
  -g, --geri-yukle YEDEK [HEDEF]
                              Yedeği geri yükle (HEDEF yoksa ~/GeriYuklenen)
      --zorla                 Geri yüklerken dolu hedefin üzerine yaz
  -v, --dogrula YEDEK         Yedeğin bozuk olup olmadığını kontrol et
  -t, --temizle               Eski yedekleri sil (kaynak başına son N tutulur)
  -r, --rapor                 Rapor üret
      --cron-ekle [ZAMAN]     Yedek + rapor işini crontab'a ekle
      --cron-kaldir           Crontab'daki görevi kaldır
      --cron-durum            Zamanlanmış görevi göster
      --ayarlar               Geçerli ayarları göster
  -h, --yardim                Bu yardımı göster

YEDEK adı tam yol ya da yalnızca dosya adı olabilir (ör. Belgeler_2026-12-20_02-00-00.tar.gz).

ÖRNEKLER
  ./yedekci.sh --yedek-al --rapor
  ./yedekci.sh --dizin ~/Projeler --dizin ~/Resimler
  ./yedekci.sh --geri-yukle Belgeler_2026-12-20_02-00-00.tar.gz ~/eski-belgeler
  ./yedekci.sh --cron-ekle "30 23 * * *"
  YEDEKCI_SAKLA=3 ./yedekci.sh --temizle

Ayar dosyası: $AYAR_DOSYASI
Log dosyası : $LOG_DOSYASI
EOF
}

# Bir seçeneğin değer alıp almadığını kontrol eder
arguman_gerekli() {
    local secenek="$1" deger="$2"
    if [[ -z "$deger" || "$deger" == -* ]]; then
        hata_ver "$secenek seçeneği bir değer ister. Yardım için: ./yedekci.sh --yardim"
        return 1
    fi
}

# -----------------------------------------------------------------------------
# cli_calistir PARAMETRELER
# -----------------------------------------------------------------------------
cli_calistir() {
    local -a dizinler=()
    local yedek_al_istendi=0 temizle_istendi=0 rapor_istendi=0 listele_istendi=0
    local ayarlar_istendi=0
    local icerik_dosyasi="" dogrula_dosyasi="" geri_dosya="" geri_hedef="" zorla="hayir"
    local cron_islem="" cron_zaman=""
    local sonuc=0

    if (( $# == 0 )); then
        cli_yardim
        return 1
    fi

    # --- 1. Parametreleri oku ---
    while (( $# > 0 )); do
        case "$1" in
            -y|--yedek-al)  yedek_al_istendi=1 ;;
            -d|--dizin)
                arguman_gerekli "$1" "${2:-}" || return 1
                dizinler+=("$2")
                shift
                ;;
            -l|--listele)   listele_istendi=1 ;;
            -i|--icerik)
                arguman_gerekli "$1" "${2:-}" || return 1
                icerik_dosyasi="$(yedek_yolu_coz "$2")"
                shift
                ;;
            -g|--geri-yukle)
                arguman_gerekli "$1" "${2:-}" || return 1
                geri_dosya="$(yedek_yolu_coz "$2")"
                shift
                # İsteğe bağlı hedef dizin
                if [[ -n "${2:-}" && "$2" != -* ]]; then
                    geri_hedef="$2"
                    shift
                fi
                ;;
            --zorla)        zorla="evet" ;;
            -v|--dogrula)
                arguman_gerekli "$1" "${2:-}" || return 1
                dogrula_dosyasi="$(yedek_yolu_coz "$2")"
                shift
                ;;
            -t|--temizle)   temizle_istendi=1 ;;
            -r|--rapor)     rapor_istendi=1 ;;
            --cron-ekle)
                cron_islem="ekle"
                if [[ -n "${2:-}" && "$2" != -* ]]; then
                    cron_zaman="$2"
                    shift
                fi
                ;;
            --cron-kaldir)  cron_islem="kaldir" ;;
            --cron-durum)   cron_islem="durum" ;;
            --ayarlar)      ayarlar_istendi=1 ;;
            -h|--yardim|--help)
                cli_yardim
                return 0
                ;;
            *)
                hata_ver "Bilinmeyen seçenek: '$1'. Yardım için: ./yedekci.sh --yardim"
                return 1
                ;;
        esac
        shift
    done

    # --dizin verildiyse --yedek-al yazılmasa da yedek alınır
    if (( ${#dizinler[@]} > 0 )); then
        yedek_al_istendi=1
    fi

    log_yaz BILGI "CLI çalıştırıldı"

    # --- 2. İşlemleri sırayla çalıştır ---
    if (( ayarlar_istendi )); then
        ayarlari_goster
    fi

    if (( yedek_al_istendi )); then
        echo ">> Yedek alınıyor..."
        yedek_al "${dizinler[@]}" || sonuc=1
        if [[ "$OTOMATIK_TEMIZLIK" == "evet" ]]; then
            temizle_istendi=1
        fi
    fi

    if (( temizle_istendi )); then
        echo ">> Eski yedekler temizleniyor..."
        eski_yedekleri_sil || sonuc=1
    fi

    if (( listele_istendi )); then
        yedekleri_listele || sonuc=1
    fi

    if [[ -n "$icerik_dosyasi" ]]; then
        yedek_icerigi "$icerik_dosyasi" || sonuc=1
    fi

    if [[ -n "$dogrula_dosyasi" ]]; then
        yedek_dogrula "$dogrula_dosyasi" || sonuc=1
    fi

    if [[ -n "$geri_dosya" ]]; then
        echo ">> Geri yükleniyor..."
        if geri_hedef="$(geri_yukle "$geri_dosya" "$geri_hedef" "$zorla")"; then
            echo "Geri yüklendi: $geri_hedef"
        else
            sonuc=1
        fi
    fi

    case "$cron_islem" in
        ekle)   cron_ekle "$cron_zaman" || sonuc=1 ;;
        kaldir) cron_kaldir || sonuc=1 ;;
        durum)  cron_durumu ;;
    esac

    if (( rapor_istendi )); then
        local rapor
        if rapor="$(rapor_uret)"; then
            echo "Rapor oluşturuldu: $rapor"
        else
            sonuc=1
        fi
    fi

    return "$sonuc"
}
