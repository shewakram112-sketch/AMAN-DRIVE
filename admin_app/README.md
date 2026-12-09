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

## Admin workflows

- **Driver applications** lists pending submissions. Open an application to
  review its details, preview image documents, save PDFs, and approve or reject
  the submitted revision with a reason.
- **Account deletion requests** is available from the driver applications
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
