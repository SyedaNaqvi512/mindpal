# Part 10b: Sign in with Google

Unzip into C:\SoftwareProjects\mindpal (the folder that holds backend and lib), say yes to replace.

## 1. Google Cloud (about 15 minutes, free)
Use any Google account to own the project. Your own account is fine, or a new "MindPal" one. People who sign in to the app can use ANY Google account; it does not need to be yours.

1. console.cloud.google.com, create a project called MindPal.
2. APIs and Services, OAuth consent screen (may be called Google Auth Platform): User type External, app name MindPal, your support e-mail, developer e-mail. Scopes: only the defaults (openid, email, profile). Save.
3. Publishing status: click **Publish app** so it says **In production**. With only these basic scopes Google does not ask for a review, and anyone can sign in. (While it says "Testing", only listed test users can.)
4. Credentials, Create credentials, OAuth client ID, type **Android**: package name com.example.mindpal and the SHA-1 of your debug key. Get it with: `cd android` then `./gradlew signingReport` and copy the SHA1 under "debug".
5. Create another OAuth client ID, type **Web application**, name "MindPal server". Copy its Client ID (ends in .apps.googleusercontent.com). This one is NOT secret.
6. Before you publish the app to the Play Store, add one more Android client with the SHA-1 of your release key (and of the Play App Signing key, from Play Console, App integrity). If you change the package name from com.example.mindpal, create a new Android client for the new name.

## 2. Server
1. In backend/MindPal.Api: `dotnet user-secrets set "Google:ClientId" "<your Web client id>"`
   (on Render or any host: environment variable `Google__ClientId`).
2. Create and apply the database change:
   `dotnet ef migrations add AddGoogleSignIn` then `dotnet ef database update`.
   Check the new migration adds two columns to users (google_subject, has_password) and the unique index ux_users_google_subject.
3. `dotnet test` in backend (new file GoogleSignInTests.cs).

## 3. App
1. `flutter pub get` (new package google_sign_in), `flutter analyze`, `flutter test`.
2. Run with the Web client id:
   `flutter run --dart-define=API_BASE_URL=<your server> --dart-define=GOOGLE_SERVER_CLIENT_ID=<Web client id>`
   (Without the Google define the button is hidden and the app works as before.)
   Add the same define to your release build and to the CI build command if CI builds the app.

## 4. What to try on the phone
- Sign in screen, Continue with Google, pick an account: you land in the app.
- Close the app, open it again: your PIN or fingerprint screen shows as before.
- Sign out, Continue with Google again: signs straight back in to the same account.
- A person who already has a MindPal account with the same e-mail: signing in with Google opens that same account and entries.
- Profile, Change password (Google account): explains there is no password. "Forgot password" on the sign-in screen lets a Google account add one.
- Settings, Delete account (Google account): asks Google to confirm instead of a password.
