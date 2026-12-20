#!/usr/bin/env bash
# =============================================================================
# lib/ortak.sh
# Ortak yardımcılar: ayar dosyasını okuma, log tutma, hata mesajları,
# bağımlılık ve yetki kontrolleri. Diğer bütün dosyalar bunları kullanır.
# =============================================================================

# Ayar dosyasının varsayılan yeri (YEDEKCI_AYAR ortam değişkeniyle değiştirilebilir)
VARSAYILAN_AYAR="${XDG_CONFIG_HOME:-$HOME/.config}/yedekci/yedekci.conf"

# Ayarlar okunmadan bir hata olursa log bu dosyaya yazılır
LOG_DOSYASI="${YEDEKCI_LOG:-$HOME/.local/share/yedekci/yedekci.log}"

# Log satırlarında hangi kipten çalışıldığı görünsün diye
YEDEKCI_KIP="${YEDEKCI_KIP:-?}"

# -----------------------------------------------------------------------------
# log_yaz SEVİYE MESAJ
#   İşlemi tarih bilgisiyle log dosyasının sonuna ekler (>>).
#   SEVİYE: BILGI, UYARI veya HATA
# -----------------------------------------------------------------------------
log_yaz() {
    local seviye="$1"
    shift
    local log_dizini
    log_dizini="$(dirname "$LOG_DOSYASI")"
    [[ -d "$log_dizini" ]] || mkdir -p "$log_dizini" 2>/dev/null
    printf '[%s] [%-5s] [%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$seviye" \
        "$YEDEKCI_KIP" "$*" >> "$LOG_DOSYASI"
}

# Hata mesajını hem log dosyasına hem de ekrana (stderr) yazar
hata_ver() {
    log_yaz HATA "$*"
    echo "HATA: $*" >&2
}

# Uyarı mesajını hem log dosyasına hem de ekrana (stderr) yazar
uyari_ver() {
    log_yaz UYARI "$*"
    echo "UYARI: $*" >&2
}

# -----------------------------------------------------------------------------
# ayarlari_yukle
#   Ayar dosyasını okur, ortam değişkenleriyle gelen değerleri uygular ve
#   değerlerin geçerli olup olmadığını kontrol eder.
#   Öncelik: ortam değişkeni > ayar dosyası > varsayılan değer
# -----------------------------------------------------------------------------
ayarlari_yukle() {
    AYAR_DOSYASI="${YEDEKCI_AYAR:-$VARSAYILAN_AYAR}"

    # İlk çalıştırmada örnek ayar dosyası kullanıcının dizinine kopyalanır
    if [[ ! -f "$AYAR_DOSYASI" ]]; then
        if ! mkdir -p "$(dirname "$AYAR_DOSYASI")" 2>/dev/null \
            || ! cp "$BETIK_DIZINI/yedekci.conf.ornek" "$AYAR_DOSYASI" 2>/dev/null; then
            hata_ver "Ayar dosyası oluşturulamadı: $AYAR_DOSYASI"
            return 1
        fi
        log_yaz BILGI "Varsayılan ayar dosyası oluşturuldu: $AYAR_DOSYASI"
        echo "Bilgi: Varsayılan ayar dosyası oluşturuldu: $AYAR_DOSYASI" >&2
    fi

    if [[ ! -r "$AYAR_DOSYASI" ]]; then
        hata_ver "Ayar dosyası okunamıyor: $AYAR_DOSYASI (izinleri kontrol edin)"
        return 1
    fi

    # Ayar dosyası bash söz dizimindedir; hatalıysa yüklenmez
    if ! bash -n "$AYAR_DOSYASI" 2>/dev/null; then
        hata_ver "Ayar dosyasında söz dizimi hatası var: $AYAR_DOSYASI"
        return 1
    fi
    # shellcheck source=/dev/null
    source "$AYAR_DOSYASI"

    # Ortam değişkenleri ayar dosyasındaki değerlerin önüne geçer
    YEDEK_DIZINI="${YEDEKCI_YEDEK_DIZINI:-${YEDEK_DIZINI:-$HOME/Yedekler}}"
    SAKLANACAK_YEDEK="${YEDEKCI_SAKLA:-${SAKLANACAK_YEDEK:-5}}"
    SIKISTIRMA="${YEDEKCI_SIKISTIRMA:-${SIKISTIRMA:-gz}}"
    OTOMATIK_TEMIZLIK="${OTOMATIK_TEMIZLIK:-evet}"
    GERI_YUKLEME_DIZINI="${GERI_YUKLEME_DIZINI:-$HOME/GeriYuklenen}"
    RAPOR_DIZINI="${YEDEKCI_RAPOR_DIZINI:-${RAPOR_DIZINI:-$YEDEK_DIZINI/raporlar}}"
    LOG_DOSYASI="${YEDEKCI_LOG:-${LOG_DOSYASI:-$HOME/.local/share/yedekci/yedekci.log}}"
    CRON_ZAMANI="${CRON_ZAMANI:-0 2 * * *}"
    DISK_UYARI_ESIGI="${YEDEKCI_ESIK:-${DISK_UYARI_ESIGI:-90}}"

    # Kaynak dizinler ortam değişkeninden "dizin1:dizin2" biçiminde de verilebilir
    if [[ -n "${YEDEKCI_KAYNAKLAR:-}" ]]; then
        IFS=':' read -r -a KAYNAK_DIZINLER <<< "$YEDEKCI_KAYNAKLAR"
    fi
    if ! declare -p KAYNAK_DIZINLER >/dev/null 2>&1; then
        KAYNAK_DIZINLER=()
    fi

    # Log dizini yoksa oluşturulur
    if ! mkdir -p "$(dirname "$LOG_DOSYASI")" 2>/dev/null; then
        echo "HATA: Log dizini oluşturulamadı: $(dirname "$LOG_DOSYASI")" >&2
        return 1
    fi

    # --- Değer kontrolleri ---
    if ! [[ "$SAKLANACAK_YEDEK" =~ ^[1-9][0-9]*$ ]]; then
        hata_ver "SAKLANACAK_YEDEK pozitif bir tam sayı olmalı (şu an: '$SAKLANACAK_YEDEK')"
        return 1
    fi
    if ! [[ "$DISK_UYARI_ESIGI" =~ ^[0-9]+$ ]] || (( DISK_UYARI_ESIGI > 100 )); then
        hata_ver "DISK_UYARI_ESIGI 0-100 arasında bir sayı olmalı (şu an: '$DISK_UYARI_ESIGI')"
        return 1
    fi
    case "$SIKISTIRMA" in
        gz|xz|bz2) ;;
        *) hata_ver "SIKISTIRMA gz, xz veya bz2 olmalı (şu an: '$SIKISTIRMA')"; return 1 ;;
    esac
    case "$OTOMATIK_TEMIZLIK" in
        evet|hayir) ;;
        *) hata_ver "OTOMATIK_TEMIZLIK evet veya hayir olmalı (şu an: '$OTOMATIK_TEMIZLIK')"; return 1 ;;
    esac

    if ! mkdir -p -- "$YEDEK_DIZINI" 2>>"$LOG_DOSYASI"; then
        hata_ver "Yedek dizini oluşturulamadı: $YEDEK_DIZINI (yetkinizi kontrol edin)"
        return 1
    fi
    YEDEK_DIZINI="$(readlink -f -- "$YEDEK_DIZINI")"
    return 0
}

# -----------------------------------------------------------------------------
# ayarlari_goster
#   Geçerli ayarları okunabilir biçimde yazar (üç kip de bunu kullanır).
# -----------------------------------------------------------------------------
ayarlari_goster() {
    local dizin
    echo "Ayar dosyası        : $AYAR_DOSYASI"
    echo "Yedek dizini        : $YEDEK_DIZINI"
    echo "Kaynak dizinler     :"
    if (( ${#KAYNAK_DIZINLER[@]} == 0 )); then
        echo "    (tanımlı değil)"
    fi
    for dizin in "${KAYNAK_DIZINLER[@]}"; do
        echo "    - $dizin"
    done
    echo "Saklanacak yedek    : her kaynak için son $SAKLANACAK_YEDEK yedek"
    echo "Otomatik temizlik   : $OTOMATIK_TEMIZLIK"
    echo "Sıkıştırma          : $SIKISTIRMA"
    echo "Geri yükleme dizini : $GERI_YUKLEME_DIZINI"
    echo "Rapor dizini        : $RAPOR_DIZINI"
    echo "Log dosyası         : $LOG_DOSYASI"
    echo "Cron zamanı         : $CRON_ZAMANI"
    echo "Disk uyarı eşiği    : %$DISK_UYARI_ESIGI"
}

# -----------------------------------------------------------------------------
# bagimlilik_kontrol KİP
#   Seçilen kip için gereken komutların kurulu olup olmadığına bakar.
#   Eksik olanları ve kurulum komutunu söyler.
# -----------------------------------------------------------------------------
bagimlilik_kontrol() {
    local kip="$1"
    local -a komutlar=(tar gzip find sort cut grep sed awk df stat numfmt)
    local -a eksik=() paketler=()
    local komut

    case "$SIKISTIRMA" in
        xz)  komutlar+=(xz) ;;
        bz2) komutlar+=(bzip2) ;;
    esac
    case "$kip" in
        gui) komutlar+=(zenity) ;;
        tui) komutlar+=(whiptail) ;;
    esac

    for komut in "${komutlar[@]}"; do
        if ! command -v "$komut" >/dev/null 2>&1; then
            eksik+=("$komut")
            case "$komut" in
                xz) paketler+=(xz-utils) ;;
                awk) paketler+=(gawk) ;;
                sort|cut|df|stat|numfmt) paketler+=(coreutils) ;;
                *) paketler+=("$komut") ;;
            esac
        fi
    done

    if (( ${#eksik[@]} > 0 )); then
        hata_ver "Eksik bağımlılık: ${eksik[*]}. Kurmak için: sudo apt install ${paketler[*]}"
        return 1
    fi

    if [[ "$kip" == "gui" && -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]]; then
        hata_ver "Grafik oturum bulunamadı. Terminalde --tui, arayüzsüz kullanım için --cli kullanın."
        return 1
    fi
    if [[ "$kip" == "tui" && ! -t 0 ]]; then
        hata_ver "TUI kipi bir terminal gerektirir. Arayüzsüz kullanım için --cli kullanın."
        return 1
    fi
    if (( EUID == 0 )); then
        uyari_ver "Araç root olarak çalışıyor; oluşturulan yedekler root kullanıcısına ait olacak."
    fi
    return 0
}

# -----------------------------------------------------------------------------
# dizin_okunabilir_mi DİZİN
#   Dizin var mı, gerçekten dizin mi ve okuma yetkimiz var mı?
# -----------------------------------------------------------------------------
dizin_okunabilir_mi() {
    local dizin="$1"
    if [[ ! -e "$dizin" ]]; then
        hata_ver "Dizin bulunamadı: $dizin"
        return 1
    fi
    if [[ ! -d "$dizin" ]]; then
        hata_ver "Bu bir dizin değil: $dizin"
