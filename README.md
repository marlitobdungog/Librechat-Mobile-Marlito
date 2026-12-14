# Orbit (LibreChat Mobile)

A native Flutter app for a self-hosted [LibreChat](https://github.com/danny-avila/LibreChat) server.
It talks to LibreChat's own web API, pinned to upstream commit `bb78404`.

## Status

- [x] Email + password login, session restore, logout
- [x] Rotating refresh-cookie handling and access-token refresh
- [x] Agent list as the first page (latest chat under each name, search, pull to refresh)
- [x] Tap an agent to open its latest chat; header New chat and History
- [x] Subagents hidden from the agent list automatically; long-press to hide or show any agent (kept on the phone only)
- [x] Chat with streaming, tool steps, markdown, stop, reconnect/resume
- [x] Attach photos, camera shots and files (up to 10 per message), shown in the chat like on the web
- [x] Tool approvals (Approve / Deny / Always allow in this chat) and answering the agent's questions, in the chat
- [ ] Edit/regenerate (open those chats on the web)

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
- 2FA: after the password, `POST /api/auth/2fa/verify-temp` with the `tempToken` and the
  authenticator code (or a backup code). Social and passkey login are not supported.

Use `AuthClient.api` (a `Dio`) for every authenticated call.

## How chat works

`lib/src/chat/` talks to the agents web API:

- `ChatApi`: chat list (`/api/convos`), agents, history (`/api/messages/:id`), start
  (`POST /api/agents/chat/agents`), stream (`GET /api/agents/chat/stream/:id`), abort, status.
- `ReplyBuilder`: turns stream frames into a reply. Frames are unnamed SSE events told apart by
  key (`created`, `event`, `sync`, `final`). Text and tool steps are placed by content index and
  step id. The final `responseMessage.text` is empty, so replies render from `content[]`.
  Unknown events are ignored.
- `ChatController`: send, stop, and reconnect with `resume=true` (up to 3 tries) if the stream
  drops. Opening a chat that is still generating attaches to it. If no final frame arrives,
  history is refetched from the server.
- Attachments: `uploadFile` posts multipart like the web (images with width/height to
  `/api/files/images`, everything else to `/api/files`); the server's `file_id` and `filepath` go in
  the `files` list of the chat start. File URLs need the bearer token, so images load via
  authed bytes.
- `test/fixtures/stream_tool_call.sse` is a real stream recorded from `bb78404`.

## Develop

```sh
flutter pub get
flutter test
flutter run
```

### Live test against a throwaway server

`test/live` signs in, chats with an agent and signs out against a real LibreChat. It is skipped unless these are set:

```sh
LIBRECHAT_URL=http://localhost:3080 LIBRECHAT_EMAIL=... LIBRECHAT_PASSWORD=... \
  LIBRECHAT_AGENT_ID=agent_... flutter test test/live
```

`test/live/live_two_factor_test.dart` covers 2FA sign-in; see its header for the variables.

Only use a disposable instance (upstream `bb78404`, `NODE_ENV=development` so the refresh
cookie isn't `Secure` over http). The login limiter allows 7 attempts per 5 minutes by
default, so raise `LOGIN_MAX` on that instance if you run the suite repeatedly.

HTTPS is required in release builds. Debug builds accept `http://` so you can point the
app at a throwaway local LibreChat (`http://10.0.2.2:3080` from the Android emulator).
Don't point dev builds at a production server.

`tool/mock_openai_server.js` is a tiny OpenAI-compatible model for that test instance (no API
key, no cost). Add it to the instance's `librechat.yaml` as a custom endpoint with
`baseURL: http://127.0.0.1:4010/v1`, then create an agent with the `calculator` tool. Messages
containing "calc" make it call the tool.
