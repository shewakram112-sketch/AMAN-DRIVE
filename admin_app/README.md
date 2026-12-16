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

## Release signing

The Verify Admin release job builds an unsigned ARM64 APK and checks signing
with a throwaway key. Only the unsigned file is uploaded. Verify the digest
against the release job summary. Never install the unsigned input.

On Android install Termux from F-Droid, run `termux-setup-storage` and
`pkg install apksigner openjdk-21`. Download the input to Downloads under
its original name. Run `bash phone-sign.sh SHA256` with the hex digest from
the trusted build. The bundled default is specific to run 49702835692.
Only enter NEW if no prior release key needs preserving. Save a strong
password in your password manager. Back up the encrypted
`~/.aman-admin/admin.p12` in a private vault before clearing Termux data.
Use the same key for updates. Never send it to support or commit it.
On Linux with Android SDK Build Tools use
`bash tools/sign_admin.sh ADMIN-unsigned.apk /private/admin.p12 signed.apk`.
