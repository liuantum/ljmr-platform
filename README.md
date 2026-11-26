# LJMR — Lalitha JMR Transport Services

One Flutter app and one API:

| Folder | What it is |
| --- | --- |
| `app/` | Flutter app. **Web**: public site, customer portal, staff portal and admin portal. **Android and iOS**: public pages and the customer portal (admin and staff sign in on the web). |
| `backend/` | Node.js + Express API with PostgreSQL. Local database on your computer now, Coolify later. |
| `docker-compose.yml` | Production stack for Coolify: PostgreSQL, API and the web app behind one domain. |

## 1. One-time setup on your Mac

```sh
brew install node@22 postgresql@16
```
Install Flutter 3.50 or newer: https://docs.flutter.dev/get-started/install/macos  
(For iOS builds you also need Xcode; for Android, Android Studio.)

## 2. Start the backend and the local database

```sh
cd backend
npm install
npm run db:init          # creates the database in backend/.local (port 54330), copies .env, applies migrations
npm run admin:create     # first admin account (asks for name, email, password)
npm run dev              # API at http://localhost:4000
```

Next time you only need `npm run db:start` and `npm run dev`. Stop the database with `npm run db:stop`.

## 3. Run the app

```sh
cd app
bash tool/setup_platforms.sh   # first time only: creates android/, ios/, web/ and applies JMR settings
flutter run -d chrome --dart-define=API_BASE_URL=http://localhost:8080 --web-port 8080   # web: public site + all portals
flutter run                    # pick an Android emulator or iOS simulator for the customer app
```

On the web, `app/web_dev_config.yaml` forwards `/api` to the local API so both share one address, like production.
Run `npm run db:migrate` after pulling changes (only the production server migrates on start).
On phones, the app finds the local API automatically (`localhost:4000`, or `10.0.2.2:4000` on the Android emulator).
For a real phone on your Wi-Fi: start the API with `HOST=0.0.0.0 npm run dev`, then
`flutter run --dart-define=API_BASE_URL=http://<your-mac-ip>:4000`.

### First steps after signing in as admin
1. **Settings → Business**: fee, UPI/bank details, and terms + privacy policy (customer sign-up stays closed until those two are filled).
2. **Settings → Document branding**: upload the JMR logo, contact line, website address for QR codes.
3. **Settings → Messaging / Integrations**: SMS, WhatsApp and email providers; PeriOne Vahan; payment gateway.
4. **Team**: add staff accounts. Assign vehicles to staff from the vehicle page.
5. **Settings → Business → App logo**: the logo shown in the website header, sign-in screens, portals and the mobile apps (falls back to the document logo).
6. **Ads**: banner slider ads, a floating ad customers can close, and a full-screen image or video ad (MP4/WebM under 25 MB) with a delayed close button and a how-often setting.

## 4. Who sees what

| | Customer (web + mobile) | Staff (web) | Admin (web) |
| --- | --- | --- | --- |
| Vehicles | own vehicles, add for approval | assigned vehicles, add (needs approval), edit | all vehicles, approve, assign, edit |
| Downloads | JMR summary, vehicle card, licence card | same, for assigned vehicles | same, all vehicles |
| Renewals | request | work assigned requests | assign and track all |
| Reminders / fines | own | assigned vehicles | all |
| Messaging | — | customers of assigned vehicles | send, broadcast, expiry alerts, log |
| Payments | pay online, or by UPI/bank with proof | — | review proofs, check online status |
| Other | profile, password, reset by code, expiry reminders on the phone | performance, profile | customers, team, set passwords, promotions, inbox, reviews, settings |

Downloaded PDFs are JMR-branded information summaries and say so on every page; they do not copy the layout of government documents.

## 5. Deploy on Coolify

1. Push this folder to a Git repository.
2. In Coolify: **New resource → Docker Compose**, point it at the repository (compose file `docker-compose.yml`).
3. Set environment variables:
   - `POSTGRES_PASSWORD` – long random password
   - `APP_ENCRYPTION_KEY` – 64 hex characters: `node -e "console.log(require('crypto').randomBytes(32).toString('hex'))"`.
     If you saved integration passwords locally, use the same key as `backend/.local/app-encryption.key` (`xxd -p -c 64 backend/.local/app-encryption.key`) when you move data.
   - `PUBLIC_SITE_URL` – e.g. `https://app.ljmr.in`
   - First deploy only: `ADMIN_NAME`, `ADMIN_EMAIL`, `ADMIN_PASSWORD` (remove them after the first admin exists)
4. Give the **web** service your domain. HTTPS is handled by Coolify. The web container forwards `/api` to the API, so everything runs on one domain.
5. Migrations run automatically every time the API starts.

Moving your local data to Coolify:
```sh
pg_dump -h 127.0.0.1 -p 54330 -U ljmr -Fc ljmr > ljmr.dump        # on your Mac
pg_restore --clean --no-owner -d "<coolify postgres url>" ljmr.dump  # against the Coolify database
```

## 6. Release the mobile apps

```sh
cd app
flutter build appbundle --dart-define=API_BASE_URL=https://app.ljmr.in   # Google Play
flutter build ipa       --dart-define=API_BASE_URL=https://app.ljmr.in   # App Store (on a Mac with Xcode)
```
Before publishing set the app icon, a release signing key (Android) and your Apple team (iOS).

## 7. Online payments

Customers tap **Payments → Pay online**. The API creates a Razorpay or Cashfree **payment link**, the app opens the provider's
secure page (UPI, cards, net banking), and the payment is confirmed by asking the provider directly, never by trusting the browser.
This works the same on web, Android and iOS without extra SDKs.

- Set it up in **Settings → Integrations → Online payment gateway** (Razorpay Key ID + secret, or Cashfree App ID + secret). Start with *Test / sandbox*.
- Status updates: when the customer returns to the app, every few seconds while they wait, and every 10 minutes on the server for anything still pending.
- Admin can press **Check status** on any pending online payment. UPI/bank transfer with screenshot proof keeps working as the fallback.

## 8. Password reset

- **Customers and staff**: *Forgot password?* on the sign-in screen sends a 6-digit code by **email** (or **SMS** if email is not set up). It is valid for 20 minutes, allows 5 tries, and signs the account out everywhere when used. Set up the email or SMS channel in **Settings → Messaging** first.
- **Admin**: **Customers** and **Team** have **Set password** to give someone a temporary password.

## 9. Expiry reminders on the phone (Android and iOS)

The app schedules reminders on the phone itself, so there is no push service, no Firebase and no cost.
Each time a customer opens the app (or their vehicles change) it reloads their document dates and schedules a notification
on each reminder day (by default 9 AM India time, **15 and 10 days before** each expiry, then **every day from 5 days to 1 day before**).
Reminders due on the same day are combined into one. They fire even when the app is closed or the phone is offline, and
are set up again after a restart.

- Customers don't set anything. Reminders start when they sign in. The only step is the one-time *Allow notifications*
  prompt that Android 13+ and iOS show; older Android phones allow it automatically.
- A background refresh (about every 12 hours on Android; on iPhone whenever iOS allows, usually daily) re-reads the dates,
  so when JMR renews a document the old reminders are replaced even if the customer never opens the app.
- WhatsApp reminders are on for every customer by default (customers can still switch them off in Profile).
- iOS allows 64 scheduled notifications per app, so the app keeps the nearest 60 and tops up on each open.
- The days and time are set in **Settings → Alerts & security** and are shared with the server's SMS/WhatsApp/email expiry
  alerts, so customers get one schedule everywhere.
- Vehicle approvals, payments and renewal updates appear in the in-app **Notifications** inbox. To also message the
  customer straight away, pick SMS and/or email under **Settings → Alerts & security → Instant alerts**.
- Website customers don't get phone reminders; they get the SMS/WhatsApp/email alerts.

## 10. Code memory with Graphify

Graphify indexes code from GitHub, so LJMR needs to be in a GitHub repository first (your GitHub account is already connected to Graphify through the LiuantX repo):

```sh
cd ~/Downloads/LJMR
git init && git add . && git commit -m "LJMR: Flutter app, API and Coolify deploy"
gh repo create ljmr --private --source . --push      # or create the repo on github.com and git push
```
Then in https://app.graphify.com → **Repositories**, enable `ljmr` (grant the Graphify GitHub app access to it if asked) and wait for the first index.
After that, Claude can answer "where is X handled / what calls Y / what breaks if I change Z" from the code graph. See `CLAUDE.md`.
