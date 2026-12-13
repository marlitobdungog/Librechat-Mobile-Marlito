# LibreChat Mobile

A native Flutter client for a self-hosted [LibreChat](https://github.com/danny-avila/LibreChat). It's a hobby project.

It's pinned to upstream LibreChat commit `bb78404` (v0.8.9 plus later commits). The app talks to the same web API the browser client uses.

## Status

Only sign-in is done so far: login, saved session, token refresh, and sign-out. Chat list, chat, and agent picker are next.

## Server requirements

- HTTPS. Release builds refuse plain `http://`, but debug builds allow it for local testing.
- Email login enabled (`ALLOW_EMAIL_LOGIN=true`). Two-factor accounts aren't supported yet.

## How auth works

These behaviours were checked against a live instance:

- The refresh token only comes as an httpOnly `refreshToken` cookie. The app reads it from `Set-Cookie`, keeps it in Keychain or Keystore through `flutter_secure_storage`, and sends it back as a `Cookie` header. The access token stays in memory.
- The refresh token rotates on every refresh, and a replaced one only works for 60 seconds. So refreshes are serialized: concurrent callers share one request, and the new token is saved before anyone uses it.
- Access tokens last 15 minutes. The app refreshes 60 seconds early, and once more if a request gets a 401.
- `/api/agents/*` rejects non-browser User-Agents with `Illegal request` and logs a ban violation each time. Every request sends a Chrome-style UA (`kBrowserUserAgent`).
- The app never sends `Origin`, so LibreChat's same-origin guard lets it through.

## Layout

```
lib/
  data/services/       LibreChatHttp (base URL + UA), AuthApi (raw calls), TokenStore
  data/repositories/   AuthRepository (session state, serialized refresh, authorized send)
  domain/models/       User
  ui/login, ui/home    Screens and view models (ChangeNotifier + ListenableBuilder)
```

## Development

```
flutter pub get
flutter analyze
flutter test            # unit + widget tests, no network
```

Live tests need a **disposable** LibreChat instance, never one with real data:

```
LIBRECHAT_URL=http://localhost:3080 LIBRECHAT_EMAIL=you@example.com LIBRECHAT_PASSWORD=... \
  flutter test test/live
```
