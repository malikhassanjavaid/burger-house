# Hungry Spot

A food-ordering app for customers and a live web dashboard for the restaurant
manager, built from one Flutter codebase with Firebase, Stripe and a small
Node.js server.

> Portfolio project. Payments run in Stripe **test** mode, and the screenshots
> show sample data.

![Manager dashboard: live orders, today's revenue and best sellers](docs/screenshots/dash-live.webp)

## Customer app

| Home | Customize | Cart | Track | Order again |
|:---:|:---:|:---:|:---:|:---:|
| <img src="docs/screenshots/app-home.webp" alt="Home screen with delivery or pickup, offers and deals" width="180"> | <img src="docs/screenshots/app-item.webp" alt="Burger page with patty choices" width="180"> | <img src="docs/screenshots/app-cart.webp" alt="Cart with three items" width="180"> | <img src="docs/screenshots/app-track.webp" alt="Confirmed order with live status" width="180"> | <img src="docs/screenshots/app-orders.webp" alt="Order history with an Order again button" width="180"> |

## Manager dashboard

| Menu: switch off what runs out | Sales analytics |
|:---:|:---:|
| <img src="docs/screenshots/dash-menu.webp" alt="Menu page with a switch for every item" width="440"> | <img src="docs/screenshots/dash-analytics.webp" alt="Sales analytics for the last seven days" width="440"> |

## Highlights

- Firebase email/password and Google authentication with mandatory six-digit
  Firebase SMS phone verification
- Searchable restaurant menu, favorites, deals, and product customization
- Cart persistence, coupon validation, delivery fees, and checkout validation
- Prices, coupons and stock checked on the server, so a modified app can never
  change what a customer pays
- Stripe card payments created and verified by the server
- Cash on Delivery, live order tracking and one-tap “Order again”
- Desktop web dashboard for live orders, the menu and sales
- Shared branded navigation, action bars, notifications, and form components
- In-app privacy/account controls and public privacy/deletion documentation
- API 36 Android configuration, upload signing, R8 protection, and adaptive icons
- 115 optimized WebP assets (about 21 MB, reduced from about 167 MB)
- Widget and service regression coverage for ordering, checkout, card input,
  navigation, notifications, account controls, and responsive layouts

## Architecture

```text
Customer app (Android)            Manager dashboard (web)
lib/main.dart                     lib/main_admin.dart
        │                                 │
        └────────────────┬────────────────┘
                         ├── Firebase Auth + Firestore   sign-in, live order updates
                         └── Node.js server (functions/) prices, coupons, stock,
                                     │                   orders, sales figures
                                     └── Stripe          test card payments

lib/
├── core/                 theme, routes, config, reusable widgets
└── features/
    ├── auth/             sign-in and phone verification
    ├── home/             menu, cart, checkout, orders, profile
    ├── kitchen/          order status updates for staff
    ├── admin/            manager dashboard
    ├── account/          privacy and deletion controls
    ├── location/         optional map/location address setup
    └── onboarding/       first-run experience
```

Card details are collected by Stripe’s native SDK. Secret Stripe keys stay in
server environment variables (Vercel or Firebase Secret Manager) and never
ship in the app or repository.

## Local setup

1. Install the Flutter SDK and an Android API 36 development environment.
2. Clone the repository and run `flutter pub get`.
3. Copy `stripe.config.example.json` to the ignored `stripe.config.json` and
   add a Stripe **test** publishable key.
4. Connect an Android device or start an emulator.
5. Run `flutter run --dart-define-from-file=stripe.config.json`.

For the configured Honor development device, the helper below starts the local
Stripe Functions emulator, establishes ADB forwarding, and runs hot reload:

```powershell
powershell -ExecutionPolicy Bypass -File ".\tools\run_hot_reload.ps1"
```

## Server (pricing, payments, orders)

All prices, coupons, Stripe payments and orders are handled by a small server
so a modified app can never change what a customer pays. The server code lives
in `functions/` (`handlers.js`, `pricing.js`, `orders.js`, `menu_catalog.json`)
and can run in three places; the app picks one at build time:

| Where | When | App setting |
|---|---|---|
| Vercel (free, no card) | Shared demo builds | `"API_BASE_URL": "https://<project>.vercel.app"` in the config file |
| Firebase Functions emulator | Local development | `run_hot_reload.ps1` (sets `USE_FIREBASE_EMULATORS`) |
| Firebase Cloud Functions | Requires the Blaze plan | No setting |

### Deploying to Vercel

1. Firebase Console → Project settings → **Service accounts** → **Generate new
   private key**. Keep the downloaded JSON file private and never commit it.
2. On [vercel.com](https://vercel.com), sign in with GitHub and **Add New →
   Project**, then import this repository.
3. Set **Root Directory** to `functions`, keep **Framework Preset** as
   *Other*, and leave the build settings empty.
4. Add the environment variables:
   - `FIREBASE_SERVICE_ACCOUNT`: the full contents of the JSON key file
   - `STRIPE_SECRET_KEY`: your Stripe **test** secret key (`sk_test_...`)
5. Deploy, then put the project URL in `stripe.config.json` as
   `API_BASE_URL` and rebuild the app. Pushing to `main` redeploys
   automatically.

Endpoints are `POST /api/<name>` for `quoteOrder`, `createPaymentIntent`,
`verifyPaymentIntent`, `placeOrder` and `deleteAccount`. They need a Firebase
ID token (`Authorization: Bearer <token>`) and use the callable wire format
(`{"data": ...}` in, `{"result": ...}` or `{"error": ...}` out).

## Running the manager dashboard

A separate web app for the owner or manager, built from the same project
(`lib/main_admin.dart`):

- **Live orders**: New → Preparing → Ready / On the way → Completed, updating
  instantly, with today's revenue and order counts. New orders ring a bell, are
  highlighted and counted in the browser tab title.
- **Menu**: switch an item off when it runs out. Customers see “Sold out”
  straight away and the server refuses it at checkout.
- **Sales analytics**: revenue by day, orders by hour, best sellers,
  delivery vs pickup, card vs cash and coupon use (calculated by the server).
- **Order history**: search, filter and copy orders as CSV for Excel.

Only accounts listed in the Firestore `admins` collection can open it.

```powershell
flutter build web -t lib/main_admin.dart --output build/admin_web --dart-define-from-file=stripe.config.json
node tools/serve_admin_web.js        # preview at http://localhost:5174
firebase deploy --only hosting       # publish to https://burger-house-80541.web.app
```

## Firebase phone verification setup

Real SMS verification is a release prerequisite, not a client-side test mode:

1. Enable the **Phone** provider in Firebase Authentication and use a Blaze
   project for production SMS billing.
2. Register debug and release SHA-1 and SHA-256 certificate fingerprints for
   `com.malikhassanjavaid.hungryspot`.
3. Keep Android app verification enabled. Configure Firebase fictional phone
   numbers and six-digit codes only in Firebase Console for development.
4. Never commit fictional numbers/codes, disable app verification in a release,
   or log OTP values and full phone numbers.

## Quality checks

```powershell
flutter analyze --no-pub
flutter test --no-pub
npm.cmd test --prefix functions
npm.cmd run lint --prefix functions
firebase emulators:exec --only firestore --project hungry-spot-phone-rules-test "npm.cmd run test:rules --prefix functions"
```

The Firestore emulator requires Java. Android Studio's bundled JBR can be used
locally when `java` is not already on `PATH`.

## Android release

The permanent package is `com.malikhassanjavaid.hungryspot`. Release signing
uses ignored local files `android/key.properties` and
`android/app/upload-keystore.jks`; never commit or share either file.

Create `production.config.json` from the checked-in example, supply the live
publishable key and support email, and then build:

```powershell
flutter build appbundle --release --dart-define-from-file=production.config.json
```

Before publishing, complete every item in
[`docs/RELEASE_CHECKLIST.md`](docs/RELEASE_CHECKLIST.md). The public documents
are [`docs/privacy-policy.html`](docs/privacy-policy.html) and
[`docs/delete-account.html`](docs/delete-account.html); enable GitHub Pages from
the `/docs` directory before entering their URLs in Play Console.

## Firebase deployment

The repository contains public Firebase client configuration, Firestore rules,
indexes, and callable Function source. Service-account credentials and Stripe
secret keys must never be committed.

```powershell
firebase deploy --only firestore:rules,firestore:indexes
firebase functions:secrets:set STRIPE_SECRET_KEY
firebase deploy --only functions
```

Use separate Stripe test/live keys and verify the active Firebase project before
every deployment. Deploy the phone-claim Firestore rules and payment Functions
together, then confirm an authenticated account without a verified phone is
rejected by both boundaries.
