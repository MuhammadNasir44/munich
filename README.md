# CoffeeMuse Pilot - Munich

A Flutter web application for discovering perfect coffee and pastry pairings.

## Features

- Responsive design for mobile and desktop web browsers
- Coffee selection with detailed profiles
- AI-powered pastry pairing recommendations
- Beautiful, modern UI with Material Design 3

## Building for Web

To build the web version:

```bash
flutter build web --release
```

The output will be in the `build/web` directory.

## Deploying to Netlify

### Option 1: Netlify CLI

1. Install Netlify CLI: `npm install -g netlify-cli`
2. Build the web app: `flutter build web --release`
3. Deploy: `netlify deploy --prod --dir=build/web`

### Option 2: Netlify Dashboard

1. Build the web app: `flutter build web --release`
2. Go to [Netlify](https://app.netlify.com)
3. Drag and drop the `build/web` folder to deploy

### Option 3: Git Integration (Recommended)

1. Push your code to GitHub/GitLab/Bitbucket
2. Connect your repository to Netlify
3. Set build command: `flutter build web --release`
4. Set publish directory: `build/web`
5. Add environment variables if needed (e.g., `OPENAI_API_KEY`)

## Environment Variables

If using OpenAI API for pairing recommendations, set these in Netlify:

- `OPENAI_API_KEY`: Your OpenAI API key
- `OPENAI_CHAT_COMPLETIONS_URL`: (Optional) Custom endpoint URL
- `OPENAI_MODEL`: (Optional) Model name (default: `gpt-4o-mini`)

## Mobile Access

The app is fully responsive and works on mobile browsers. Users can:
- Access the app via the Netlify link on their mobile device
- Add it to their home screen for a native app-like experience
- Use it in both portrait and landscape orientations

## Getting Started

This project uses Flutter. For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/).
