# Alsina Scholar Updater — VPS (Ubuntu 24.04 LTS, Tencent Lighthouse)

Sumber data tunggal sejak **2026-12-21**. Menggantikan `update.ps1` di PC
(Task Scheduler `Alsina-Scholar-Update` sudah di-**disable** sebagai cadangan).

## Kenapa pindah ke VPS

| Masalah di PC | Selesai dengan VPS |
|---|---|
| PC mati saat jadwal (19–20 Des 2026) | VPS nyala 24/7 |
| Task di-skip karena pakai baterai (`DisallowStartIfOnBatteries`) | Tidak ada baterai |
| Task terlewat tidak dikejar | `Persistent=true` mengejar saat hidup |
| PC harus menyala 3x sehari | Tidak perlu |

**Penting — IP datacenter:** GitHub Actions diblokir Scholar (198.xx/Azure).
IP VPS Tencent Cloud ini **terbukti tidak diblokir** (uji 2026-12-21:
`GS OK (cloudscraper): citations=582`). Kalau suatu saat diblokir, jalur
fallback adalah meng-enable kembali task PC.

## Langkah pemasangan (sekali saja)

```bash
# 1) dependensi
sudo apt-get update -qq
sudo apt-get install -y python3-pip python3-venv
python3 -m pip install --user --break-system-packages \
    curl_cffi cloudscraper beautifulsoup4 lxml requests

# 2) repositori
mkdir -p ~/alsina && cd ~/alsina
git clone https://github.com/opin22/alsina-scholar-widget.git
git clone https://github.com/opin22/widget-statistic-jurnal.git
cp alsina-scholar-widget/vps/update.sh ./update.sh
chmod +x update.sh
sed -i 's/\r$//' update.sh          # buang CRLF kalau dicommit dari Windows

# 3) token GitHub (fine-grained PAT, scope: Contents RW + Metadata RO)
#    Simpan di ~/alsina/.ghtoken, mode 600. JANGAN commit.
printf '%s' 'github_pat_xxx' > ~/alsina/.ghtoken
chmod 600 ~/alsina/.ghtoken

# 4) systemd
sudo cp alsina-scholar-widget/vps/alsina-update.{service,timer} /etc/systemd/system/
sudo sed -i 's/\r$//' /etc/systemd/system/alsina-update.*
sudo systemctl daemon-reload
sudo systemctl enable --now alsina-update.timer

# 5) uji
~/alsina/update.sh
sudo systemctl start alsina-update.service && sudo journalctl -u alsina-update.service -n 20
systemctl list-timers alsina-update.timer
```

## Arsitektur data

```
VPS (~/alsina/update.sh, systemd timer 3x/hari)
  1. scrape Scholar + SINTA  -> widget-statistic-jurnal/data.json
  2. commit + push repo HERO      (opin22/widget-statistic-jurnal)
  3. copy data.json -> repo SIDEBAR, commit + push
                                  (opin22/alsina-scholar-widget)
       |
       v
  GitHub Actions (deploy-only, dipicu push) -> GitHub Pages
       |
       v
  Kedua iframe di halaman OJS menampilkan angka yang SAMA
```

`data.json` adalah satu-satunya sumber angka; langkah 3 menyalin berkas yang
persis sama sehingga hero & sidebar tidak mungkin berbeda.

## Jebakan yang sudah ditangani (jangan diulang)

1. **`%h` tidak jalan di `StandardOutput`** — error
   `Failed to set up standard output`. Pakai path absolut.
2. **Token di `.git/config`** — skrip mengirim token per-perintah push/fetch,
   tidak pernah `git remote set-url` ber-token permanen.
3. **Ref `origin/master` basi** — fetch pakai refspec eksplisit
   `master:refs/remotes/origin/master`.
4. **Clone di folder sementara** — repo ditaruh di `~/alsina` (permanen).
   Clone rusak/hilang dideteksi via `git rev-parse --git-dir` lalu di-clone ulang.
5. **Timezone VPS beda** — timer pakai waktu lokal VPS (di sini `Asia/Shanghai`),
   bukan WIB. Sesuaikan `OnCalendar` atau set `timedatectl set-timezone Asia/Jakarta`.
6. **Push gagal diam-diam** — semua kegagalan ditulis eksplisit ke
   `~/alsina/update.log`, termasuk stderr.

## Pemantauan

```bash
tail -20 ~/alsina/update.log          # riwayat scrape & push
systemctl list-timers alsina-update.timer
sudo journalctl -u alsina-update.service -n 30
curl -s https://opin22.github.io/alsina-scholar-widget/data.json | head -12
```

Kalau `updated` di data.json tertinggal >1 hari padahal VPS hidup:
periksa log, kemungkinan Scholar mulai memblokir IP VPS.
