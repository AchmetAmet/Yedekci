#!/usr/bin/env bash
# =============================================================================
# yedekci.sh - Pardus için Yedekleme ve Geri Yükleme Aracı
# BLM0365 Linux Araçları ve Kabuk Programlama - 2026-2027 Güz Projesi
#
# Kullanım:
#   ./yedekci.sh --gui              Grafik arayüz (Zenity)
#   ./yedekci.sh --tui              Terminal arayüzü (whiptail)
#   ./yedekci.sh --cli <işlemler>   Arayüzsüz kip (cron bu kipi kullanır)
#   ./yedekci.sh --rapor            İşlem doğrudan verilirse CLI kipi seçilir
#   ./yedekci.sh --yardim           Yardım
#
# Bu dosya yalnızca kip seçimini yapar. Asıl işi lib/islevler.sh yapar;
# üç arayüz de aynı fonksiyonları çağırır.
# =============================================================================

set -o pipefail

# Betiğin gerçek yolu (cron'dan veya sembolik linkten çağrılsa da doğru çalışır)
BETIK_YOLU="$(readlink -f "${BASH_SOURCE[0]}")"
BETIK_DIZINI="$(dirname "$BETIK_YOLU")"
SURUM="1.0"
export BETIK_YOLU BETIK_DIZINI SURUM

# Kütüphane dosyalarını yükle
for kutuphane in ortak islevler cli tui gui; do
    if [[ ! -r "$BETIK_DIZINI/lib/$kutuphane.sh" ]]; then
        echo "HATA: lib/$kutuphane.sh bulunamadı. Aracı proje dizininden çalıştırın." >&2
        exit 1
    fi
    # shellcheck source=/dev/null
    source "$BETIK_DIZINI/lib/$kutuphane.sh"
done

# -----------------------------------------------------------------------------
# ana PARAMETRELER
#   İlk parametreye göre çalışma kipini seçer.
# -----------------------------------------------------------------------------
# shellcheck disable=SC2034  # YEDEKCI_KIP lib/ortak.sh içinde kullanılıyor
ana() {
    local kip="${1:-}"

    ayarlari_yukle || return 1

    case "$kip" in
        --gui)
            YEDEKCI_KIP="GUI"
            bagimlilik_kontrol gui || return 2
            gui_baslat
            ;;
        --tui)
            YEDEKCI_KIP="TUI"
            bagimlilik_kontrol tui || return 2
            tui_baslat
            ;;
        --cli)
            shift
            YEDEKCI_KIP="CLI"
            bagimlilik_kontrol cli || return 2
            cli_calistir "$@"
            ;;
        -h|--yardim|--help)
            cli_yardim
            ;;
        -V|--surum)
            echo "Yedekçi $SURUM"
            ;;
        "")
            # Parametre verilmezse ortama uygun kip seçilir
            if [[ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]] && command -v zenity >/dev/null 2>&1; then
                YEDEKCI_KIP="GUI"
                bagimlilik_kontrol gui || return 2
                gui_baslat
            elif [[ -t 0 ]] && command -v whiptail >/dev/null 2>&1; then
                YEDEKCI_KIP="TUI"
                bagimlilik_kontrol tui || return 2
                tui_baslat
            else
                cli_yardim
            fi
            ;;
        *)
            # --rapor, --yedek-al gibi işlemler doğrudan verilirse CLI kipi
            YEDEKCI_KIP="CLI"
            bagimlilik_kontrol cli || return 2
            cli_calistir "$@"
            ;;
    esac
}

ana "$@"
exit $?
