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
`flutter build web` to build the static site. A web deployment requires its
exact HTTPS origin in the existing backend's CORS configuration. This branch
adds the app only. Mobile requests do not depend on browser CORS.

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
