# SPN Test Launcher

Menu di desktop Raspberry Pi untuk memilih **service pengujian** yang dijalankan (PCB QC Tester, Locker Cell Tester, dan service berikutnya).

- Tidak ada service yang aktif saat Raspi menyala, dan launcher sendiri juga tidak berjalan di latar belakang.
- Hanya satu service berjalan dalam satu waktu. Saat memilih service, service lain otomatis dihentikan.
- Di dalam setiap service ada tombol **Keluar Service**. Service berhenti, layar kembali ke desktop, dan tidak ada service yang tertinggal berjalan.
- Menutup layar dengan Alt+F4 juga menghentikan service.

## Pemakaian

1. Klik dua kali ikon **SPN Test Launcher** di desktop. Ikon yang sama juga ada di menu aplikasi dan di taskbar.
2. Pilih kartu service. Bila service banyak, gunakan kolom **Cari** atau tombol kategori.
3. Selesai menguji, tekan **Keluar Service**, lalu pilih **Ya, keluar** di dialog konfirmasi.

## Instalasi / instal ulang

```bash
sudo bash ~/spn-launcher/install-launcher.sh
```

Installer melakukan hal berikut:

- Memasang unit dari folder `units/` ke systemd, **tanpa** auto-start saat boot.
- Mematikan auto-start semua `*-tester.service`.
- Memasang aturan polkit agar user desktop boleh start/stop `*-tester.service` tanpa password.
- Menghapus kiosk otomatis lama.
- Membuat shortcut di desktop, menu aplikasi, dan taskbar.

## Menambah service baru (mis. tester ke-3 s/d ke-20)

1. **Program service** menyajikan web UI di port 8080. Port lain juga boleh; tulis port itu di field `url`.
2. **Tombol Keluar Service**:
   - Salin `common/spn-exit.js` dan `common/spn-exit.css` ke folder web program.
   - Pasang tombol berikut di header:
     ```html
     <link rel="stylesheet" href="spn-exit.css">
     <button type="button" class="spn-exit" id="spnExit" data-endpoint="/api/exit_service"></button>
     <script src="spn-exit.js"></script>
     ```
   - Backend menangani `POST /api/exit_service` seperti ini: matikan semua output, balas `{"ok": true}`, lalu keluar dengan **exit code 0**. Contoh Python:
     `threading.Timer(0.6, lambda: os.kill(os.getpid(), signal.SIGTERM)).start()`
3. **Unit systemd** dibuat di `units/<nama>-tester.service`. Salin dari `units/pcb-tester.service`. Aturannya:
   - Nama **wajib** berakhiran `-tester.service`, karena izin polkit hanya untuk pola itu.
   - Pakai `Restart=on-failure`, bukan `always`, supaya Keluar Service tidak di-restart.
   - **Jangan** beri bagian `[Install]`, supaya service tidak aktif saat boot.
   - Placeholder `@HOME@` dan `@USER@` diisi otomatis oleh installer.
4. **Daftar di launcher**: salin `services/_contoh-service.json.txt` menjadi `services/30-nama-tester.json`, lalu isi:

   | Field | Isi |
   |---|---|
   | `id` | id unik |
   | `name`, `description` | judul & keterangan di kartu |
   | `category` | kelompok (tombol filter muncul otomatis bila > 1 kategori) |
   | `icon` | `chip`, `locker`, `display`, `relay`, `serial`, `gauge`, `gate`, `power`, `sensor`, `generic` (selain itu = inisial nama) |
   | `color` | warna aksen, mis. `#22c55e` |
   | `unit` | nama unit systemd |
   | `url` | alamat UI service |
   | `health` | path yang dicek sampai service siap (mis. `/api/state` atau `/`) |
   | `order` | urutan kartu (kecil = di depan) |
   | `enabled` | `false` untuk menyembunyikan tanpa menghapus |

5. Jalankan ulang `sudo bash ~/spn-launcher/install-launcher.sh`. File `services/*.json` langsung terbaca tanpa instal ulang, tetapi unit systemd perlu dipasang ulang.

## Struktur

| File | Keterangan |
|---|---|
| `launcher.py` | Program launcher. Web server 127.0.0.1:8099 dan Chromium kiosk hanya berjalan selama launcher dibuka |
| `web/` | Tampilan menu |
| `services/*.json` | Daftar service (satu file per service) |
| `units/*.service` | Template unit systemd |
| `common/spn-exit.*` | Tombol Keluar Service yang dipakai bersama |
| `install-launcher.sh` | Installer (butuh sudo) |

## Troubleshooting

- **Klik kartu memunculkan "Interactive authentication required":** aturan polkit belum terpasang, atau nama unit tidak berakhiran `-tester.service`. Jalankan ulang installer.
- **"tidak merespon":** lihat log yang tampil di layar, atau jalankan `journalctl -u <unit> -n 50`.
- **Launcher manual dari terminal** (lihat log): `python3 ~/spn-launcher/launcher.py`
