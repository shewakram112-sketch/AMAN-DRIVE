# AMAN DRIVE

AMAN DRIVE is a ride booking Android application.

## Project Goals

- Customer and Driver separate sections.
- Mobile number login with OTP.
- Admin approval for drivers.
- Local City and City to City bookings.
- Bike, Rickshaw, Non-AC Car, AC Car, Loader Rickshaw and Shehzore.
- GPS pickup and destination.
- Secure backend and PostgreSQL database.
- Separate fare rules for each vehicle.

## Technology

- Flutter
- Dart
- Android

## Project Status

Initial development setup.

## Optional pickup map and route preview

The app supports a compact pickup map when its build defines both
`MAP_TILE_URL` (an HTTPS tile template with `{z}`, `{x}` and `{y}`) and
`MAP_TILE_ATTRIBUTION` (the provider's required attribution). Use a public tile
template without secrets and confirm the provider permits app traffic. Without
these settings, the GPS point can still be adjusted using the direction buttons.

Set `ROUTING_BASE_URL` in the backend environment to a trusted OSRM-compatible
service to enable customer road-distance previews. Use HTTPS outside a private
network. The routing service receives the selected pickup and destination
coordinates and must support the `driving` profile. No provider is configured
by default. With a vehicle selected, the route preview includes a PKR estimate
when an effective fare rule and its driver costs are configured and the route
supplies both distance and time. The estimate includes the configured pickup
allowance and the 10% driver commission. The route price and cost estimate are
advisory. The customer and selected driver can agree on a different positive
fare, and only the customer can lock it. The platform records a 10% commission
on the agreed transportation fare. Intercity previews also need
one effective return rule for the vehicle and the trip direction. The expected
empty return distance and time are weighted by the probability of returning
empty and the configured return-cost factor. Missing or overlapping matches
leave the fare unavailable. Return probabilities are configured inputs.
Confirmed return bookings and automatic demand analysis are pending. The
migrations include no tariffs. Previewing does not lock the booking price or
create a commission ledger entry.

## Direct sign-in in development

Use a separate test backend and database with the project migrations applied.
Set these variables on the test backend:

- `AUTH_MODE=development` and a private `AUTH_SECRET`.
- `DEV_LOGIN_KEY` to a private random key, for example one generated with
  `openssl rand -hex 32`. Keep it out of Git and Flutter build arguments.
- `DEV_TEST_PHONE` to the existing, dedicated test account's number in
  `+923XXXXXXXXX` format. Give that user the `customer` role.
- For end-to-end bookings with a separate driver, set `DEV_DRIVER_PHONE` to an
  existing test user with the `driver` role and a driver profile. Otherwise
  driver sign-in uses `DEV_TEST_PHONE`. The test login respects the existing
  driver approval status.

For a local web test with the API listening on port 8000:

```bash
flutter run -d chrome --dart-define=ENABLE_DEV_LOGIN=true \
  --dart-define=API_BASE_URL=http://localhost:8000
```

Choose Customer or Driver and enter the test login key instead of an OTP.
Use the standalone Admin app for administrator access.
Direct sessions expire after one hour. To return to OTP and invalidate direct
sessions, unset `DEV_LOGIN_KEY`, restart the test backend, and run Flutter
without `ENABLE_DEV_LOGIN`. Release builds always show the standard sign-in
screens, and the production `AUTH_MODE=spext` disables direct sign-in.

## Admin sign-in

Apply migrations through `025_admin_totp.sql` before opening the dashboard.
A server operator can provision an admin for an existing user ID through a
private terminal. Run the command with the API database environment loaded and
grant only the permissions the account needs.

```bash
python -m admin_auth USER_ID EMAIL --review-drivers --manage-pricing
```

Run this from the backend directory or inside the API container. The command
asks for the new password twice. Reprovisioning replaces that user’s admin
credentials and permissions and revokes their previous admin sessions.
Use a unique password of at least 15 characters and an HTTPS API endpoint.
Sign in to the standalone Admin app with email and password. Sessions expire
after one hour. Customer and driver OTP sessions grant no admin access.

The [fare planning workbook](docs/AMAN-DRIVE-Fare-Planning.xlsx) collects rates
for both booking modes and all six vehicles. The market example is kept on a
separate sheet.
