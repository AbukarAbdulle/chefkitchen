# ChefMate (chefkitchen)

ChefMate is a Flutter cooking assistant. You take a photo of your ingredients
(for example the inside of your fridge), an AI model recognizes what is in the
picture and suggests recipes you can cook with it. You can also chat with an
AI chef and save the recipes you like.

## Features

- **Sign in** with email/password or Google (Firebase Authentication)
- **Scan ingredients** with the camera or an image upload; an AI vision model
  lists the ingredients it sees
- **Recipe suggestions** generated from the recognized ingredients
- **Chef AI chat**: ask cooking questions and get recipes in a conversation
- **My recipes**: saved recipes are stored per user in Cloud Firestore

The app UI is in German.

## Tech stack

- Flutter (web, Android, iOS)
- Firebase Authentication and Cloud Firestore
- [OpenRouter](https://openrouter.ai) for the AI models (vision and text)
- `flutter_dotenv` to load the API key from a `.env` file

## Getting started

### Requirements

- [Flutter SDK](https://docs.flutter.dev/get-started/install) (stable channel)
- Google Chrome (to run the web version)
- Your own OpenRouter API key

### 1. Get the code and the packages

```bash
git clone <this-repo-url>
cd chefkitchen
flutter pub get
```

### 2. Add your OpenRouter key in a `.env` file

The AI features need **your own** OpenRouter API key. No key is included in
this repository.

1. Create a key at <https://openrouter.ai/keys>.
2. Copy the example file and put your key in it:

   ```bash
   cp .env.example .env
   ```

   ```env
   OPENROUTER_API_KEY=your-openrouter-key-here
   ```

The `.env` file is listed in `.gitignore`, so it is never committed. It must
exist before you build, because `pubspec.yaml` loads it as an asset.

> **Note:** On Flutter web, files listed as assets are delivered to the
> browser. Anyone who can open your running app can see the key. Use this
> setup for local development only and do not deploy a build that contains
> your real key.

### 3. Run the app

```bash
flutter run -d chrome
```

For Android or iOS, connect a device or start an emulator and run
`flutter run`.

### Firebase

The app is connected to a Firebase project through `lib/firebase_options.dart`.
To use your own Firebase project instead, run
[`flutterfire configure`](https://firebase.google.com/docs/flutter/setup) and
enable Email/Password and Google sign-in in Firebase Authentication, plus
Cloud Firestore.

## Project structure

```
lib/
  main.dart                    # app, screens and navigation
  services/ai_services.dart    # OpenRouter calls (vision, recipes, chat)
  services/recipe_repository.dart  # saving recipes to Firestore
  firebase_options.dart        # Firebase configuration
functions/                     # Firebase Cloud Functions (TypeScript)
```
