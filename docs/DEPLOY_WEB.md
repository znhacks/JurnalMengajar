# Deploy Jurnal Mengajar (Flutter Web) via GitLab CI/CD

Alur pipeline mengikuti pola repo `umrahqu-marketplace`: `install → analyze → build → package → deploy → notify`, image di-pin by digest, satu `resource_group: production-deploy`, `retry`, health check di server, dan notifikasi Telegram yang graceful-skip bila variabel tidak ada. Khusus Flutter: `pub get`, `flutter analyze`, `flutter build web`, lalu image Docker berisi static build yang dilayani Nginx internal.

Deploy target: LXC via SSH + `docker compose pull/up`. Frontend dilayani container Nginx internal di port 8080; reverse proxy publik ada di LXC lain.

Konfigurasi backend (Supabase self-hosted) sudah ditanam di `lib/core/config/supabase_config.dart`, sehingga tidak ada variabel env aplikasi yang perlu diset di CI/CD.

## Variabel GitLab CI/CD

Buat di **Settings → CI/CD → Variables**. Satu variabel utama untuk seluruh konfigurasi deploy:

| Variable | Type | Masked | Protected | Keterangan |
|---|---|---|---|---|
| `DEPLOY_CONFIG_B64` | Variable | ✅ | ✅ | Base64 dari JSON berisi kredensial registry, SSH, dan alamat LXC |

Isi JSON sebelum di-base64:

```json
{
  "registry_user": "ci-deploy",
  "registry_password": "...",
  "ssh_private_key_b64": "...",
  "lxc_host": "10.10.0.11",
  "lxc_user": "root",
  "lxc_path": "/opt/jurnalmengajar"
}
```

Buat isinya:

```sh
base64 -w0 deploy.json
```

Lalu tempel output ke `DEPLOY_CONFIG_B64` dan hapus `deploy.json`. Variabel ini dipakai oleh job `package`, `deploy`, dan `notify` lewat anchor `.deploy_config`. Job `install`, `analyze`, dan `build` tidak memerlukannya.

### Variabel opsional notifikasi

| Variable | Keterangan |
|---|---|
| `TELEGRAM_BOT_TOKEN` | Token bot Telegram |
| `TELEGRAM_CHAT_ID` | Chat/channel tujuan |

Keduanya masked + protected. Bila kosong, job notify tetap sukses dan mencetak `Telegram vars unset, skipping notification`.

### Runner

Semua job memakai tag runner `server5` (sama seperti repo referensi). Pastikan runner tersebut privileged + mendukung `docker:27-dind` untuk job `package`.

`main` harus protected branch bila variabel dicentang *Protect*.

## Alur job

- `install` — `flutter pub get` dengan `PUB_CACHE` di-cache menurut `pubspec.lock`.
- `analyze` — `flutter analyze` sebagai gate; gagal menghentikan pipeline.
- `build` — `flutter build web --release --base-href=/`, validasi `index.html`, `main.dart.js`, `manifest.json`, `flutter_bootstrap.js`, artifact disimpan 1 jam.
- `package` — parsing `DEPLOY_CONFIG_B64`, login registry, `docker build` dari `jurnalmengajar/Dockerfile`, push tag `$CI_COMMIT_SHORT_SHA` dan `latest`.
- `deploy` — parsing config, SSH key dari base64, `ssh` check, `docker compose pull/up` di LXC, health check `manifest.json` dan `/` pada port 8080 dengan 12 retry × 5 detik; bila gagal, tampilkan `docker compose ps` + logs dan job gagal.
- `notify-failure` / `notify-success` — kirim hasil deploy ke Telegram bila variabel tersedia.

Tag image: `latest` + `$CI_COMMIT_SHORT_SHA` (atau nama tag git). Pipeline berjalan pada branch `main`.

## Penyiapan LXC (sekali)

```sh
mkdir -p /opt/jurnalmengajar
cd /opt/jurnalmengajar
# salin docker-compose.yml dari repo ini
docker login registry.ubig.web.id
docker compose pull
docker compose up -d
docker compose ps
```

Container listen `0.0.0.0:8080` → Nginx di LXC lain melakukan `proxy_pass http://<IP-LXC>:8080;`.

Reverse proxy harus meneruskan header:

```nginx
proxy_set_header Host $host;
proxy_set_header X-Forwarded-Proto $scheme;
proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
```

## Konfigurasi eksternal

1. Supabase self-hosted (`https://supabase-jurnal.ubigdev.com`):
   - Site URL = `https://<domain>`
   - Redirect URLs = `https://<domain>/`, `https://<domain>/**`, `https://<domain>/login-callback`, `https://<domain>/reset-password`, `https://<domain>/callback.html`
   - CORS origins memuat `https://<domain>`
   - Provider Google aktif bila tombol login Google dipakai
2. Google Cloud OAuth client (bila login Google dipakai):
   - Authorized JavaScript origins = `https://<domain>`
   - Authorized redirect URIs = `https://supabase-jurnal.ubigdev.com/auth/v1/callback`

Login Google, WA Nobox, dan FCM memakai konfigurasi yang sudah ada di source/Supabase; pipeline tidak menyuntikkan `--dart-define`.

## Verifikasi

```sh
curl -fsS http://<IP-LXC>:8080/manifest.json
curl -fsS http://<IP-LXC>:8080/
curl -i  http://<IP-LXC>:8080/login | head -5
```

Di browser:
- `/` → splash/login
- refresh di `/login`, `/reset-password` tetap 200 (SPA fallback)
- login email, login Google (bila diaktifkan)
- buat jurnal + export PDF/Excel
- notifikasi WA Nobox via config sekolah/Edge Function

## Rollback

Ubah `IMAGE_TAG` di `.env` ke SHA lama lalu:

```sh
cd /opt/jurnalmengajar
docker compose pull && docker compose up -d
```

Atau jalankan ulang pipeline lama lewat **Run pipeline → tag/sha sebelumnya**.
