# Yedekçi: Pardus için Yedekleme ve Geri Yükleme Aracı

**BLM0365 Linux Araçları ve Kabuk Programlama, 2026-2027 Güz Dönemi Projesi**
**Seçilen modül:** 3.3 Yedekleme ve Geri Yükleme Aracı

**Öğrenci:** Achmet Amet, 22360859371

---

## Tanıtım

Yedekçi, seçilen dizinlerin tarihli ve sıkıştırılmış `tar` yedeklerini alan, eski yedekleri otomatik silen, yedekleri doğrulayıp geri yükleyen ve rapor üreten bir Bash aracıdır. Bütün işi kendi Bash fonksiyonları yapar. Üç arayüz de aynı fonksiyonları çağırır:

| Kip | Komut | Kullanılan araç |
|-----|-------|-----------------|
| Grafik arayüz (GUI) | `./yedekci.sh --gui` | Zenity |
| Terminal arayüzü (TUI) | `./yedekci.sh --tui` | whiptail |
| Arayüzsüz (CLI) | `./yedekci.sh --cli --yedek-al --rapor` | — (cron bu kipi kullanır) |

### Özellikler

- Seçilen dizinlerin `.tar.gz`, `.tar.xz` veya `.tar.bz2` yedeğini alma. Yedek adına tarih ve saat eklenir: `Belgeler_2026-12-20_02-00-00.tar.gz`
- Her kaynak dizin için yalnızca son **N** yedeği tutma. Fazlası otomatik silinir.
- Yedeğin içeriğini listeleme (izin, sahip, boyut)
- Yedeği seçilen bir dizine geri yükleme. Hedef doluysa onay istenir.
- Yedeğin bozuk olup olmadığını doğrulama
- Rapor: alınan yedekler, boyutları, kaynak bazında özet, kalan disk alanı ve doluluk uyarısı
- Rapor üreten işi crontab'a ekleme ve crontab'dan kaldırma
- Bütün işlemleri ve hataları tarih bilgisiyle log dosyasına yazma

## Dizin yapısı

```
Yedekci/
├── yedekci.sh            # Giriş noktası: kip seçimi
├── yedekci.conf.ornek    # Örnek ayar dosyası
├── lib/
│   ├── ortak.sh          # Ayar okuma, log, hata ve bağımlılık kontrolleri
│   ├── islevler.sh       # Asıl işi yapan fonksiyonlar (yedek, geri yükleme, rapor, cron)
│   ├── cli.sh            # Komut satırı kipi
│   ├── tui.sh            # whiptail arayüzü
│   └── gui.sh            # Zenity arayüzü
└── README.md
```

## Bağımlılıklar

| Paket | Ne için | Pardus'ta |
|-------|---------|-----------|
| `bash` (5+), `coreutils`, `tar`, `gzip`, `findutils`, `grep`, `sed`, `gawk` | Temel işlevler | Kurulu gelir |
| `zenity` | GUI kipi | Genellikle kurulu gelir |
| `whiptail` | TUI kipi | Genellikle kurulu gelir |
| `cron` | Zamanlama | Genellikle kurulu gelir |
| `xz-utils`, `bzip2` | Yalnızca `SIKISTIRMA=xz` veya `bz2` seçilirse | Kurulu gelir |

Araç eksik bir bağımlılık bulursa çalışmaz ve hangi paketin kurulması gerektiğini söyler.

## Kurulum

```bash
sudo apt update
sudo apt install git zenity whiptail cron

git clone https://github.com/AchmetAmet/Yedekci.git
cd Yedekci
chmod +x yedekci.sh
./yedekci.sh --yardim
```

İlk çalıştırmada `~/.config/yedekci/yedekci.conf` ayar dosyası otomatik oluşturulur.

## Kullanım

### GUI (Zenity)

```bash
./yedekci.sh --gui
```

### TUI (whiptail)

```bash
./yedekci.sh --tui
```

Menüde ok tuşlarıyla gezilir, Enter ile seçilir. Onay kutularında Boşluk tuşu işaretler.

### CLI

```bash
./yedekci.sh --yedek-al                        # Ayardaki dizinlerin yedeğini al
./yedekci.sh --dizin ~/Projeler                # Belirli bir dizinin yedeğini al
./yedekci.sh --listele                         # Yedekleri listele
./yedekci.sh --icerik Belgeler_2026-12-20_02-00-00.tar.gz
./yedekci.sh --dogrula Belgeler_2026-12-20_02-00-00.tar.gz
./yedekci.sh --geri-yukle Belgeler_2026-12-20_02-00-00.tar.gz ~/eski-belgeler
./yedekci.sh --geri-yukle Belgeler_2026-12-20_02-00-00.tar.gz ~/eski-belgeler --zorla
./yedekci.sh --temizle                         # Eski yedekleri sil
./yedekci.sh --rapor                           # Rapor üret
./yedekci.sh --ayarlar                         # Geçerli ayarları göster
```

Birden çok işlem tek komutta verilebilir. Sıra her zaman yedek, temizlik, rapordur:

```bash
./yedekci.sh --cli --yedek-al --rapor
```

### Cron ile zamanlama

```bash
./yedekci.sh --cron-ekle                 # Ayardaki CRON_ZAMANI ile (varsayılan her gece 02:00)
./yedekci.sh --cron-ekle "30 23 * * 1-5" # Hafta içi her gün 23:30
./yedekci.sh --cron-durum
./yedekci.sh --cron-kaldir
```

Eklenen satır `# YEDEKCI-OTOMATIK` işaretini taşır. Kaldırma işlemi yalnızca bu satırı siler, crontab'daki diğer görevlere dokunmaz.

## Ayarlar

Ayarlar `~/.config/yedekci/yedekci.conf` dosyasından okunur:

| Ayar | Varsayılan | Açıklama |
|------|-----------|----------|
| `KAYNAK_DIZINLER` | `~/Belgeler`, `~/Masaüstü` | Yedeklenecek dizinler (Bash dizisi) |
| `YEDEK_DIZINI` | `~/Yedekler` | Yedeklerin yazılacağı dizin |
| `SAKLANACAK_YEDEK` | `5` | Kaynak başına tutulacak yedek sayısı |
| `OTOMATIK_TEMIZLIK` | `evet` | Yedekten sonra eskileri otomatik sil |
| `SIKISTIRMA` | `gz` | `gz`, `xz` veya `bz2` |
| `GERI_YUKLEME_DIZINI` | `~/GeriYuklenen` | Varsayılan geri yükleme yeri |
| `RAPOR_DIZINI` | `~/Yedekler/raporlar` | Raporların yeri |
| `LOG_DOSYASI` | `~/.local/share/yedekci/yedekci.log` | Log dosyası |
| `CRON_ZAMANI` | `0 2 * * *` | Cron zamanlaması |
| `DISK_UYARI_ESIGI` | `90` | Disk doluluğu bu yüzdeyi geçince uyarı verilir |

Ortam değişkenleri ayar dosyasındaki değerlerin önüne geçer:

```bash
YEDEKCI_SAKLA=3 ./yedekci.sh --temizle
YEDEKCI_KAYNAKLAR="$HOME/Projeler:$HOME/Resimler" ./yedekci.sh --yedek-al
```

Diğer değişkenler: `YEDEKCI_AYAR`, `YEDEKCI_YEDEK_DIZINI`, `YEDEKCI_SIKISTIRMA`, `YEDEKCI_LOG`, `YEDEKCI_ESIK`, `YEDEKCI_RAPOR_DIZINI`.

## Log dosyası

Örnek log satırları:

```
[2026-12-20 02:00:01] [BILGI] [CLI] Yedek alınıyor: /home/ogrenci/Belgeler -> /home/ogrenci/Yedekler/Belgeler_2026-12-20_02-00-01.tar.gz
[2026-12-20 02:00:02] [BILGI] [CLI] Yedek tamamlandı: /home/ogrenci/Yedekler/Belgeler_2026-12-20_02-00-01.tar.gz (12MB)
[2026-12-20 02:00:02] [HATA ] [CLI] Dizin bulunamadı: /home/ogrenci/Masaüstü
```

## Zorunlu özellikler tablosu

| No | Özellik | Dosya | Satır | Açıklama |
|----|---------|-------|-------|----------|
| 1 | Üç çalışma kipi | `yedekci.sh` | 45-88 | `--gui`, `--tui`, `--cli` parametresiyle `case` içinde kip seçimi |
| | | `lib/gui.sh`, `lib/tui.sh`, `lib/cli.sh` | tamamı | Üç arayüz de `lib/islevler.sh`'deki aynı fonksiyonları çağırır |
| 2 | Cron ile zamanlama | `lib/islevler.sh` | 439 (`cron_ekle`), 464 (`cron_kaldir`), 422 (`cron_durumu`) | Rapor üreten CLI komutu crontab'a eklenir ve kaldırılır |
| 3 | Log tutma | `lib/ortak.sh` | 22-30 (`log_yaz`, `>>`) | Tarihli log satırı |
| | | `lib/islevler.sh` | 94, 166, 222 ... | Komut hataları `2>>"$LOG_DOSYASI"` ile loga eklenir |
| 4 | Fonksiyonlar | `lib/islevler.sh` | 111 (`yedek_al`), 256 (`geri_yukle`), 309 (`eski_yedekleri_sil`), 339 (`rapor_uret`) | Projede 50'den fazla fonksiyon vardır |
| 5 | Koşul ve döngüler | `lib/islevler.sh` | 171 (`if`), 129 (`for`), 296 (`while`) | |
| | | `lib/cli.sh` | 76 (`case`) | Parametre ayrıştırma |
| | | `lib/tui.sh` | 197 (`while true`) | Menü döngüsü |
| 6 | Dizi | `yedekci.conf.ornek` | 17 | `KAYNAK_DIZINLER` dizisi |
| | | `lib/islevler.sh` | 112, 294 | `dizinler` dizisi, `sayac` ilişkisel dizisi |
| | | `lib/ortak.sh` | 160 | Bağımlılık listesi dizisi |
| 7 | Pipe zinciri | `lib/islevler.sh` | 93-97 | `find \| sort \| cut \| grep` (4 komut) |
| | | `lib/islevler.sh` | 373 | `sort \| uniq -c \| sort -rn \| awk` |
| 8 | Düzenli ifade | `lib/islevler.sh` | 11 | Yedek adı deseni |
| | | `lib/islevler.sh` | 97 (`grep -E`), 41 (`sed -E`), 376 (`awk`), 406 (cron zamanı) | |
| | | `lib/ortak.sh` | 103 | `[[ =~ ]]` ile sayı kontrolü |
| 9 | Ayarlar | `lib/ortak.sh` | 50 (`ayarlari_yukle`), 75 (`source`), 78-86 (ortam değişkenleri) | Ayar dosyası ve ortam değişkenleri |
| 10 | Hata kontrolü | `lib/ortak.sh` | 158 (eksik bağımlılık), 198 (root uyarısı), 208 ve 229 (yetkisiz erişim) | |
| | | `lib/islevler.sh` | 167 (`tar` çıkış kodu), 67 (geçersiz yedek dosyası) | |
| | | `lib/cli.sh` | 50 (eksik değer), 122 (bilinmeyen seçenek) | Hatalı girdi |

> Not: Satır numaraları son sürüme göredir. Kod değişirse güncellenmelidir.
