<p align="center">
  <img src="assets/brand/mindpal_logo_1024.png" alt="MindPal logo" width="120">
</p>

# MindPal

**AI-Powered Daily Mood Journal and CBT Reflection Assistant**

A final year project at Punjab Tianjin University of Technology (PTUT), Lahore.
Project ID: PTUT-PRJ-056. Student: Syeda Malaika Fatima (24-ST-063). Academic advisor: Dr. Zaigham Mushtaq.

MindPal is an Android app where a student writes or speaks a short daily reflection and, if they choose, gets a gentle five-part reflection based on Cognitive Behavioral Therapy. The journal is encrypted and stays on the phone. MindPal is a self-reflection tool. It is not therapy and it does not give medical advice.

## Live system

| Part | Address |
|---|---|
| Cloud API | https://mindpal-api.onrender.com |
| Admin portal | https://mindpal-admin.vercel.app |
| Repository | https://github.com/SyedaNaqvi512/mindpal |

The API runs on a free Render plan, so it sleeps when idle and the first request can take about a minute.

## Features

- **Journal:** five-emoji mood check-in (stored as 1 to 5), text entries, voice dictation (the phone turns speech into text; MindPal never records or uploads audio), feeling tags, history with search and filters
- **Reflection:** five parts (acknowledgement, a thinking pattern as a suggestion, questions on facts and assumptions, a balanced thought, one small next step). A reflection is a draft until the student accepts, edits or dismisses it, and can be rated helpful or not helpful. Only the rating is sent, never the text
- **Safety:** the entry is checked on the phone first. High-risk text shows a support message with the verified helpline and no AI is called, with or without consent
- **Offline:** a basic rule-based quick reflection is offered when there is no internet or the AI fails
- **Exercises:** 13 guided exercises in four groups, with no points, levels or failure messages. An exercise counts as completed only when real answers were given
- **Insights:** charts worked out on the phone, gentle writing-day counts, a thinking-pattern tracker, and an optional PDF summary that contains counts only
- **Account and lock:** sign-in with e-mail (six-digit code) or Google, consent before any AI request, 4-digit PIN with optional fingerprint and recovery questions, one private encrypted space per account on the phone, account deletion (sign-in blocked at once, data removed within 24 hours)
- **Backup:** optional end-to-end encrypted cloud backup with a passphrase and a recovery key, and an optional weekly automatic backup
- **Extras:** warm daily reminders and a daily thought (local notifications), a home-screen widget, Learn articles in English and Urdu (in Settings)
- **Themes:** four complete looks, not only colours: Lavender Dream (soft and rounded), Rose and Cream (paper journal), Sky Mist (clean and minimal), Midnight Lavender (night glow)
- **Admin portal:** counts only, never journal text. Admin can search users and suspend, reactivate or process a deletion

## Privacy by design

| On the phone only (encrypted) | On the server |
|---|---|
| Journal entries and tags, reflections, exercise answers, mood history, insights | E-mail, name, password hash, consent records, usage counts, feedback and safety counts |

The text of one entry is sent to the server once to create a reflection, only after consent and the safety check. The server does not store it. The administrator can see counts only.

## Architecture

Three tiers:

1. **Client:** Flutter app (Android) with an encrypted SQLCipher database, and a React admin portal in a browser.
2. **Application:** stateless ASP.NET Core Web API (.NET 10). It handles sign-in, consent, the reflection pipeline, counts and health checks. It is the only part that calls the Gemini API and the e-mail service.
3. **Data:** PostgreSQL (accounts, consent and counts only).

## Repository layout

```
lib/                     Flutter app (features: auth, consent, journal, exercises, insights,
                         learn, applock, reminders, safety, settings, onboarding)
test/                    Flutter tests
backend/MindPal.Api/     ASP.NET Core API
backend/MindPal.Api.Tests/  xUnit tests
portal/                  React + Vite + TypeScript admin portal (if kept in this repo)
.github/workflows/       CI, portal build and deploy workflows
DECISIONS.md             Decision log (D-01 to D-36): where the build differs from the SRS
DEPLOYMENT.md            Names of the host settings (no values)
```

## Tech stack

| Layer | Technology |
|---|---|
| Mobile app | Flutter, Dart, Riverpod, SQLCipher, secure storage, speech to text, local authentication, local notifications, Fraunces and Nunito fonts |
| API | ASP.NET Core (.NET 10), Entity Framework Core, Npgsql, JWT, BCrypt |
| Database | PostgreSQL (Neon) |
| AI and e-mail | Gemini API, Brevo HTTPS API for e-mail codes (Gmail SMTP for local development only) |
| Admin portal | React, TypeScript, Vite, Recharts (Vercel) |
| Hosting and CI/CD | Render (Docker), Neon, Vercel, GitHub Actions |

## Run it locally

Requirements: Flutter SDK (Dart 3.12 or newer), .NET 10 SDK, PostgreSQL, Node.js, Android Studio or a real Android phone.

### 1. Backend

Set these as user secrets (local) or host environment settings (deployment, with two underscores instead of a colon). **Never put values in the repository.**

| Setting | Meaning |
|---|---|
| `ConnectionStrings:MindPal` | PostgreSQL connection string |
| `Jwt:Key` | random value, 32 or more characters |
| `Database:MigrateOnStart` | `true` creates or updates the tables on start |
| `Gemini:ApiKey`, `Gemini:Model` | AI service |
| `Google:ClientId` | Google Web client id (optional; without it the Google button is hidden) |
| `Email:Provider` | `Brevo` in deployment, `Smtp` locally |
| `Email:Brevo:ApiKey`, `Email:Brevo:SenderEmail` | Brevo settings |
| `Admin:Email`, `Admin:Password` | first admin account, created on start |
| `Cors:AdminOrigins` | address of the admin portal |

```bash
cd backend/MindPal.Api
dotnet user-secrets set "Jwt:Key" "<random value>"
# set the other settings in the same way
dotnet run
```

Check that it works: `GET /health` and `GET /health/db`.

### 2. Mobile app

```bash
flutter pub get
# Android emulator reaches the host through 10.0.2.2. For a USB phone use: adb reverse tcp:5141 tcp:5141
flutter run --dart-define=API_BASE_URL=http://localhost:5141 --dart-define=GOOGLE_SERVER_CLIENT_ID=<web client id>
```

### 3. Admin portal

```bash
cd portal
npm install
npm run dev          # http://localhost:5173
```

The portal reads the API address from `VITE_API_BASE_URL`. On the API, set `Cors:AdminOrigins` to the portal address.

## Tests

```bash
flutter test                                   # 627 tests
dotnet test backend/MindPal.Api.Tests          # 230 tests, 17 need a database
```

The 17 integration tests run only when the `MINDPAL_TEST_DB` environment variable points to a test database. Coverage of the core domain logic is 93.3 percent (CI gate: 70 percent).

## Build the release app

```bash
flutter build apk --release --dart-define=API_BASE_URL=https://mindpal-api.onrender.com --dart-define=GOOGLE_SERVER_CLIENT_ID=<web client id>
```

Signing uses `android/key.properties` and a keystore file. **Never commit either of them.**

## Deployment and CI/CD

- **CI** runs the Flutter and backend tests on every pull request. The `main` branch is protected (pull request and passing CI required).
- **Portal** builds and audits the admin portal.
- **Deploy** runs after CI passes on `main`, calls the Render deploy hook (stored as a secret), waits for the database check and verifies the live health endpoint, the 401 check and security headers.

## Security summary

bcrypt (work factor 12) for passwords, 15-minute access tokens with rotating refresh tokens, account lock-out, rate limits, request size limit, HTTPS, security headers, the PIN and recovery answers stored only as salted PBKDF2 hashes, and AES-256-GCM backups (PBKDF2 with 210,000 rounds for the passphrase). The server re-checks the admin role on every admin request, and Google ID tokens are verified by the server itself. The code was reviewed against the OWASP Top 10 and one gap (security headers) was found and fixed.

## Known limitations

- No controlled beta with volunteers and no load test
- Free hosting: the API sleeps when idle and plans can change
- The AI depends on an outside service and its quota
- The safety screen is rule based and cannot catch every crisis
- Server database export is a manual step; there is no external uptime monitor yet
- E-mail is sent from a Gmail address through Brevo, so codes may reach the spam folder; a sender on an owned domain is planned
- Journal text exists only on the phone: uninstalling the app removes it unless the encrypted backup was turned on

## Future work (not built)

- Optional, consent-based, read-only smartwatch heart-rate integration through Android Health Connect (stored only on the phone, no medical claims)
- Publication on Google Play
- Paid hosting, scheduled database export, uptime monitor
- Controlled beta, load test, counsellor review of exercise wording, iOS app, Urdu interface

## Disclaimer

MindPal is a self-reflection tool. It does not diagnose, treat or replace professional care. If you are in crisis, contact a local emergency number or a trusted person.

## Author

Syeda Malaika Fatima, Software Engineering Technology, PTUT Lahore.
