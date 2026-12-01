# Deploy Jurnal Mengajar (Flutter Web) via GitLab CI/CD

Alur pipeline mengikuti pola repo `umrahqu-marketplace`: `install → analyze → build → package → deploy → notify`, image di-pin by digest, `tags: server5`, `resource_group: production-deploy`, `retry`, health check di server, dan notifikasi Telegram yang graceful-skip bila variabel tidak ada. Khusus Flutter: `pub get`, `flutter analyze`, `flutter build web`, lalu image Docker berisi static build yang dilayani Nginx internal.

Deploy target: LXC via SSH + `docker compose pull/up`. Frontend dilayani container Nginx internal di port 8080; reverse proxy publik ada di LXC lain.

Konfigurasi backend (Supabase self-hosted) sudah ditanam di `lib/core/config/supabase_config.dart`, sehingga tidak ada variabel env aplikasi yang perlu diset di CI/CD.

## Variabel GitLab CI/CD

Buat di **Settings → CI/CD → Variables → Add variable**. Nama variabel sengaja disamakan dengan pola `umrahqu-marketplace` agar mudah dikelola tim.

| Key | Type | Masked | Protected | Isi |
|---|---|---|---|---|
| `DEPLOY_PATH` | Variable | — | ✅ | `/opt/jurnalmengajar` (folder berisi `docker-compose.yml` di LXC) |
| `DEPLOY_SSH_KEY` | **File** | — | ✅ | Private key SSH mentah (multiline), bukan base64 |
| `DEPLOY_KNOWN_HOSTS` | **File** | — | ✅ | Output `ssh-keyscan -H <ip-lxc>` |
| `LXC_HOST` | Variable | — | ✅ | IP/host LXC tujuan, mis. `10.10.0.11` |
| `REGISTRY_USER` | Variable | ✅ | ✅ | User registry `registry.ubig.web.id` |
| `REGISTRY_PASSWORD` | Variable | ✅ | ✅ | Password/token registry |
| `TELEGRAM_BOT_TOKEN` | Variable | ✅ | ✅ | Opsional; kosong → notify skip |
| `TELEGRAM_CHAT_ID` | Variable | ✅ | ✅ | Opsional; kosong → notify skip |

`LXC_USER` tidak perlu dibuat: default `root` sudah ditetapkan di `.gitlab-ci.yml`. Ubah nilai `LXC_USER` di YAML bila user SSH Anda bukan `root`.

`DEPLOY_SSH_KEY` bertype **File**: GitLab menyimpan isinya ke file temporary dan variable berisi *path* file tersebut. Pipeline menyalin key ke `~/.ssh/deploy_key`, menambah newline akhir bila terpotong, lalu memvalidasi dengan `ssh-keygen`. `DEPLOY_KNOWN_HOSTS` tidak dipakai lagi (host key di-refresh via `ssh-keyscan`). Karena File variable tidak bisa di-mask isinya, centang **Protected** dan jangan pernah mencetak isinya di job.

`main` harus protected branch agar variabel Protected tersedia.

## Cara mengisi variabel File

```sh
# DEPLOY_SSH_KEY → tempel seluruh isi ~/.ssh/id_ed25519
cat ~/.ssh/id_ed25519

# DEPLOY_KNOWN_HOSTS → tempel output ini
ssh-keyscan -H 10.10.0.11
```

Di GitLab, pilih **Type: File** sebelum menyimpan. Jangan base64-kan. Pastikan baris terakhir private key diakhiri newline (Enter setelah `-----END OPENSSH PRIVATE KEY-----`) — pipeline juga menambahkannya otomatis kalau terpotong.

## Alur job

- `install` — `flutter pub get` dengan `PUB_CACHE` di-cache menurut `pubspec.lock`.
- `analyze` — `flutter analyze` sebagai gate.
- `build` — `flutter build web --release --base-href=/`, validasi `index.html`, `main.dart.js`, `manifest.json`, `flutter_bootstrap.js`; artifact 1 jam.
- `package` — login registry dengan `REGISTRY_USER`/`REGISTRY_PASSWORD`, build Dockerfile, push `$CI_COMMIT_SHORT_SHA` + `latest`.
- `deploy` — salin SSH key & known_hosts dari File variable, SSH check, `docker compose pull/up` di `$DEPLOY_PATH`, health check `manifest.json` dan `/` di port 8080 (12×5 detik); gagal → tampilkan `docker compose ps` + logs.
- `notify-failure` / `notify-success` — kirim hasil ke Telegram bila token & chat ID tersedia.

## Penyiapan LXC (sekali)

Tidak perlu manual. Job `deploy` otomatis membuat `$DEPLOY_PATH` dan menulis `docker-compose.yml` bila belum ada. Pastikan variabel `DEPLOY_PATH` di GitLab menunjuk folder yang diinginkan (misalnya `/opt/jurnalmengajar`).

Verifikasi manual bila perlu:

```sh
cd /opt/jurnalmengajar
docker compose ps
```

Container listen `0.0.0.0:8080` → Nginx di LXC lain:

```nginx
proxy_set_header Host $host;
proxy_set_header X-Forwarded-Proto $scheme;
proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
proxy_pass http://<IP-LXC>:8080;
```

## Konfigurasi eksternal

1. Supabase self-hosted (`https://supabase-jurnal.ubigdev.com`):
   - Site URL = `https://<domain>`
   - Redirect URLs = `https://<domain>/`, `https://<domain>/**`, `https://<domain>/login-callback`, `https://<domain>/reset-password`, `https://<domain>/callback.html`
   - CORS origins memuat `https://<domain>`
2. Google Cloud OAuth (bila login Google dipakai):
   - Authorized JavaScript origins = `https://<domain>`
   - Authorized redirect URIs = `https://supabase-jurnal.ubigdev.com/auth/v1/callback`

Pipeline tidak menyuntikkan `--dart-define`; konfigurasi aplikasi tetap dari `supabase_config.dart`.

## Verifikasi

```sh
curl -fsS http://<IP-LXC>:8080/manifest.json
curl -fsS http://<IP-LXC>:8080/
curl -i  http://<IP-LXC>:8080/login | head -5
```

## Rollback

```sh
cd /opt/jurnalmengajar
# ubah IMAGE_TAG di .env ke SHA lama
docker compose pull && docker compose up -d
```
