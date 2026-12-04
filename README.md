# CommNEUcate

CommNEUcate is a Flutter lost-and-found app for NEU. Students can report found items, browse reports, submit claims, and chat about item recovery. The project also includes an admin portal for approvals, disputes, and QR scanning.

## Built with

- Flutter and Dart
- Supabase Auth and database
- `image_picker`, `mobile_scanner`, and `qr_flutter`

## Getting started

1. Install the Flutter SDK and platform tooling for your target platform.
2. Clone this repository and enter the project folder.
3. Install packages with `flutter pub get`.
4. Run the app with `flutter run`.

The app currently initializes its Supabase project in `lib/main.dart`. To use a different backend, update the Supabase URL and publishable key there and configure the required authentication, database tables, and Row Level Security policies in Supabase.

The Flutter app supports light and dark appearance. Choose the mode from the icon on the sign-in screen or the **Dark mode** switch in your profile settings; your choice is saved on this device. The dark theme retains the existing purple and teal palette.

## AI image tag suggestions

The Flutter and web report forms send a resized photo to the authenticated `suggest-image-tags` Supabase Edge Function. The function verifies the user's account is approved, asks Gemini for a confident item name, short visible-detail description, and useful tags, and filters generic or duplicate suggestions. The app fills only blank name and description fields, preserving text the user has entered. Users can edit all suggestions and add or remove tags before submitting. If AI is uncertain or unavailable, users can enter the details manually.

To enable AI suggestions in a Supabase project, set a Gemini API key as an Edge Function secret and deploy the function:

```sh
supabase secrets set GEMINI_API_KEY=your-gemini-api-key
supabase functions deploy suggest-image-tags
```

The key stays on the server and is never included in the app. The Edge Function requires an authenticated, approved Supabase user.

## Checks

Run static analysis with:

```sh
flutter analyze
```

Run the widget tests with:

```sh
flutter test
```

## Platforms

The repository includes Flutter platform folders for Android, iOS, web, Windows, macOS, and Linux. Plugin support and required tooling can vary by platform; build and run with the corresponding Flutter target.
