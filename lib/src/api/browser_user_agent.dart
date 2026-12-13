/// LibreChat's `/api/agents/*` routes reject any User-Agent that ua-parser
/// does not recognise as a browser. The rejection is an HTTP 200 with an SSE
/// body `event: error / data: {"message":"Illegal request"}`, and each one
/// adds a violation score that can lead to a ban. Dart's default
/// `Dart/3.x (dart:io)` fails, so every request must send a Chrome-like UA.
///
/// Confirmed against LibreChat upstream bb78404 (see the v1 API map doc).
const String kBrowserUserAgent =
    'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';
