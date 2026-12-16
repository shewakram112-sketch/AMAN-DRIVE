# AMAN DRIVE ADMIN

The standalone Flutter app for AMAN DRIVE operators. The Android application ID
is `com.amandrive.admin`. Use Flutter 3.50.2 or newer and run commands from
this directory.

## Run and verify

```sh
flutter pub get
flutter analyze
flutter test
flutter run --dart-define=API_BASE_URL=https://your-aman-drive-api.example
```

For Android use an attached device or emulator. Production APKs and app
bundles require a separate Android signing configuration. Use `-d chrome` for web and
`flutter build web` to build the static site. For a cross-origin deployment,
set `ADMIN_WEB_ORIGINS` on the API service to a comma-separated list of exact
HTTPS web origins and deploy the backend from a revision that supports that
setting. For this Cloud Preview, the origin is:

```text
https://b3adacf173048191b11b3ae30fbb1384--3000--preview.chatgpt.site
```

After deployment, an `OPTIONS` request to `/admin/auth/login` with that origin,
`Access-Control-Request-Method: POST`, and
`Access-Control-Request-Headers: content-type` should return HTTP 200 and echo
the origin in `Access-Control-Allow-Origin`. Mobile requests do not depend on
browser CORS.

Without an override, the app uses the existing AMAN DRIVE Render API.
`API_BASE_URL` must be HTTPS. Use an already provisioned admin account with its
email, password, and six-digit authenticator code. The backend grants the same
permissions and session lifetime as the existing admin panel.

## Private Cloud Preview

When the Render service cannot yet allow the preview origin, serve the Admin
build and its API under the same private preview URL. The preview server
forwards only the Admin API paths and the health check to the fixed Render
HTTPS endpoint. It passes the admin bearer token and JSON body to Render,
does not forward preview cookies, and keeps API responses out of caches.

From `admin_app/`, substitute the HTTPS origin shown for port 3000 in the
current Cloud environment:

```sh
PREVIEW_ORIGIN=https://b3adacf173048191b11b3ae30fbb1384--3000--preview.chatgpt.site
flutter build web --pwa-strategy=none --dart-define=API_BASE_URL="$PREVIEW_ORIGIN/_admin_api"
python tools/serve_preview.py --origin "$PREVIEW_ORIGIN" --port 3000
```

Use this server behind the authenticated Cloud Preview. For a standalone web
deployment that calls Render directly, configure `ADMIN_WEB_ORIGINS` on Render
as described above. The default direct API URL also remains available for
Android.

For a login timeout, start the preview server with `--trace-login` and
capture its standard output. Each trace shows elapsed time at upload read,
upstream response headers and body, and the final write to the preview client.
When available, the Render request ID can be matched to the Render dashboard
logs. The trace omits request and response bodies, passwords, authenticator
codes, and bearer tokens.

## Admin workflows

- **Driver applications** lists pending submissions. Open an application to
  review its details, preview image documents, save PDFs, and approve or reject
  the submitted revision with a reason.
- **Account deletion requests** is available from the dashboard and driver applications
  toolbar. A pending request can be completed after confirmation once no
  active ride is blocking it.
- **Manage fares** edits fares and operating costs by booking mode and vehicle.
  City to City also opens the existing return-cost rule editor.
- **Daily driver report** shows ride totals, overdue commission, and individual
  unpaid entries. Record payment after the company receives it.
- **Sign out** revokes the admin session and returns to sign-in.

Use staging accounts and synthetic driver documents for manual acceptance
testing. Flutter tests cover the sign-in and review flows against mocked HTTP
responses and exercise the existing pricing and commission screens.

## Android APK and device testing

1. Install Android Studio and use **SDK Manager** to install Android SDK
   Platform 36, Build-Tools, Platform-Tools, and Android SDK Command-line
   Tools. Install the side-by-side NDK version shown in
   `flutter doctor -v` or requested by Gradle. The tested Flutter 3.50.2 SDK
   declares `28.2.13676358`. The Android build uses Java 17-compatible
   bytecode. Use Android Studio's bundled JDK unless Flutter reports an
   incompatible Java version.
2. Verify the SDK path in Android Studio. If Flutter does not detect the SDK,
   configure that path, then review and accept the Android SDK licenses.

   ```sh
   flutter config --android-sdk /path/to/Android/Sdk
   flutter doctor --android-licenses
   flutter doctor -v
   ```

3. From `admin_app/`, build a debug APK against a staging HTTPS backend.
   Enable USB debugging on a device and authorize your computer, or create
   and boot an emulator from Android Studio's Device Manager.

   ```sh
   flutter pub get
   flutter build apk --debug --dart-define=API_BASE_URL=https://your-staging-api.example
   adb devices -l
   adb -s DEVICE_SERIAL install -r build/app/outputs/flutter-apk/app-debug.apk
   ```

4. Verify that both apps appear on the phone and can be launched separately.
   In the Admin app, check authenticator sign-in, each permission group,
   document preview and PDF saving, driver approval, account deletion,
   pricing, daily totals, payment recording, and sign-out. Exercise writes
   on staging records. For release distribution configure an Admin-specific
   signing key and verify the signed build separately.

## Branch builds

On pushes that change this app on `admin-app-development`, open GitHub Actions
and select **AMAN DRIVE ADMIN Android**. After the checks pass, download
`AMAN-DRIVE-ADMIN-arm64.apk` directly on an ARM64 device. The file needs no
extraction. Compare its SHA-256 with the Actions job summary before installing.
This is a test build. Disposable runner signing keys may change between builds.

The default service follows the customer and driver app on main
(`https://aman-drive-uiek.onrender.com`). Confirm the deployment with the
operator before entering credentials. Sign-in checks `GET /health` first.
Wait for the code field to become available, then enter a fresh code.
Retrying the connection only repeats the health check.

## Release signing with an existing key

1. In GitHub Actions open a successful **Verify Admin release** run on
   `admin-app-development`. Check the commit and attempt. Use the link and
   64-character file SHA-256 together from that summary. Never calculate the
   trusted value from an unverified download. The input cannot be installed.
2. Locate the original Admin PKCS12 file in private Termux storage, your
   laptop or encrypted backups. Confirm its certificate SHA-256 with a trusted
   previous Admin release. Never share it or its password. If missing, stop.
   Creating a different identity requires separate approval. Back up before
   removing Termux, changing sources or clearing app data.
3. Use Termux and the Termux:API Android add-on from the same source such as
   F-Droid. Install the command-line packages in Termux.

   ```sh
   pkg install termux-api apksigner openjdk-21 aapt unzip coreutils diffutils
   command -v termux-storage-get aapt zipalign apksigner
   ```

   Check that all four paths appear and zipalign supports -P. With Termux in
   the foreground test the picker on a harmless text file first.

   ```sh
   probe=$(mktemp -d)
   termux-storage-get "$probe/sample"
   # After selection and copying, check the file size.
   wc -c "$probe/sample"
   ```

   If the picker fails, check the matching add-on and package versions.
   No All Files Access or termux-setup-storage is required.
4. Keep both scripts from the trusted commit together in a private directory.
   Use the original key at ~/.aman-admin/admin.p12 with alias aman-admin.
   Set ADMIN_KEY_ALIAS only for another known alias. From the scripts folder
   run the following with the exact digest in place of SHA256.

   ```sh
   bash phone-sign.sh SHA256
   ```

   Select only the downloaded APK. The picker may return immediately.
   A mismatch, cancellation or incomplete copy stops signing after up to
   three minutes. Ctrl+C stops sooner. Enter the password only in the local
   signing prompt. Compare the printed certificate fingerprint with your
   trusted record. The verified output stays in ~/.aman-admin. Run the
   printed termux-open command to open just the APK with Android. If blocked,
   keep Play Protect enabled. A signature does not guarantee acceptance.
5. On Linux with Android SDK Build Tools, JDK, unzip and ANDROID_HOME set,
   use the following from admin_app. Use a private output directory.

   ```sh
   bash tools/sign_admin.sh ADMIN-unsigned.apk SHA256 /private/admin.p12 /private/signed.apk
   ```

The build job runs the unsigned preflight. Both local routes verify the exact package,
ARM64, SDK limits, archive integrity and 16 KB ZIP alignment, then check the
signature normally and specifically for Android 15. Only the optional signing job can use the configured Admin secrets.

## Optional GitHub Admin signing

The release stays unsigned until the repository variable
`AMAN_ADMIN_CERT_SHA256` is configured. Leave it unset until the owner has
approved and protected the `aman-admin-signing` environment. Restrict that
environment to the exact branch `admin-app-development` and require a trusted
reviewer. Review the workflow and signing script for the run commit before
approving any deployment. This repository is public. Signed artifacts can
be downloaded by users with Actions artifact access.

Keep a separate encrypted backup under owner control. GitHub Secrets cannot
be read back. The environment needs `AMAN_ADMIN_P12_BASE64` (single-line
base64 of the existing PKCS12) and `AMAN_ADMIN_P12_PASSWORD` (single-line
password shared by the store and alias `aman-admin`). Never put these in
repository variables, commits, logs or chat. The public certificate SHA-256
goes in the repository variable as 64 hex digits without separators, last.
Do not use an APK digest for the certificate fingerprint.

Run **Verify Admin release** on the Admin branch or re-run all jobs on an
approved commit. Check that the sign job passed and download only
`AMAN-DRIVE-ADMIN-release.apk` for installation. A skipped sign job means
there is no signed release. Play Protect can still warn.
