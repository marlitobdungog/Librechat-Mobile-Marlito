# LibreChat Mobile

A native Flutter app for a self-hosted [LibreChat](https://github.com/danny-avila/LibreChat) server.
It talks to LibreChat's own web API, pinned to upstream commit `bb78404`.

## Status

- [x] Email + password login, session restore, logout
- [x] Rotating refresh-cookie handling and access-token refresh
- [ ] Chat list
- [ ] Chat with streaming and tool steps
- [ ] Agent picker

## How auth works

`lib/src/auth/auth_client.dart` owns the session. Things the API spike found that shape it:

- **Browser User-Agent.** `/api/agents/*` rejects non-browser UAs with an HTTP 200
  `Illegal request` SSE body and records a violation. Every request sends the
  Chrome-like UA in `lib/src/api/browser_user_agent.dart`. No `Origin` header is sent.
- **Rotating refresh cookie.** `POST /api/auth/refresh` returns a new `refreshToken`
  cookie each time; the old one works for 60 s, then 401s. Refreshes are coalesced so
  only one runs at a time, and the cookie jar always holds the newest cookie.
- **Session end.** 401/403 from refresh clears the cookie and saved user and returns to
  login with the server's reason. Network errors keep the cookie.
- **Storage.** Cookies and the saved user live in the platform keystore
  (`flutter_secure_storage`). The 15-minute access token is kept in memory only and
  refreshed 60 s before it expires, or once after a 401.
- 2FA, social and passkey login are not supported yet.

Use `AuthClient.api` (a `Dio`) for every authenticated call.

## Develop

```sh
flutter pub get
flutter test
flutter run
```

### Live test against a throwaway server

`test/live` signs in and out against a real LibreChat. It is skipped unless these are set:

```sh
LIBRECHAT_URL=http://localhost:3080 LIBRECHAT_EMAIL=... LIBRECHAT_PASSWORD=... flutter test test/live
```

Only use a disposable instance (upstream `bb78404`, `NODE_ENV=development` so the refresh
cookie isn't `Secure` over http). The login limiter allows 7 attempts per 5 minutes by
default, so raise `LOGIN_MAX` on that instance if you run the suite repeatedly.

HTTPS is required in release builds. Debug builds accept `http://` so you can point the
app at a throwaway local LibreChat (`http://10.0.2.2:3080` from the Android emulator).
Don't point dev builds at a production server.
