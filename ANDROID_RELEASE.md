# Building the MindPal release APK

Needs: android/key.properties (see key.properties.example) and the keystore file kept
outside the repository, with a second copy stored somewhere safe.

    flutter build apk --release ^
      --dart-define=API_BASE_URL=https://mindpal-api.onrender.com ^
      --dart-define=GOOGLE_SERVER_CLIENT_ID=<web client id>

Output: build/app/outputs/flutter-apk/app-release.apk

Without android/key.properties the release build falls back to the debug key.
That APK is fine for a quick test but must never be published.
