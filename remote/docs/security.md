# Autopilot Remote — how it works and security

Back to the [Autopilot Remote README](../README.md).

## Data flow

```
 phone ── Wi-Fi / Tailscale ──▶ autopilot-remote server (your PC) ──▶ <project>/.claude/autopilot/
         every request signed          signature-checked JSON API          log.md, on  (read)
         (the token is never sent)                                         stop        (write)
                                                  │
                                                  ▼  writes
                                  <config>/autopilot-remote/inbox/<session>/*.msg   (outside the project)
                                                  │
                          autopilot's Stop hook ◀─┘ hands them to Claude (renamed .sent; deleted once seen)
```

## Security

- **Permissions from the phone (#120).** `GET`/`POST /api/permissions` read and write the project's permissions
  profile (what autopilot may do without asking). They are signed like every other call: whoever holds the token can
  widen what Claude may do in a paired project, up to "full trust" (never past the hard limits the hook keeps), as
  they could already send it instructions. The server accepts only known presets and switches with the right types
  (domains and MCP servers stay chat-only), writes the file in the config folder with a temp file and a rename, mode
  600, and refuses a profile path that is a link or not a regular file.
- **The token never travels over the network.** A random 256-bit token (`~/.claude/autopilot-remote.json`,
  mode 600) is shared once through the pairing QR code (in the URL fragment, which browsers never send or log).
  After that every API call is signed: headers `X-AR-Time`, `X-AR-Nonce` (16 random bytes, hex) and
  `X-AR-Sig` = HMAC-SHA256(token, `METHOD\nPATH(+query)\nTIME\nNONCE\nSHA256hex(BODY)`), compared in constant
  time. A request is valid for 120 s after it was signed (and may be dated at most 10 s ahead of the computer) and each nonce is accepted once, so someone listening on the Wi-Fi sees
  signatures, not the token, and can neither replay nor alter requests. The phone computes the HMAC in plain
  JavaScript (`sign.js`) because WebCrypto is unavailable on http pages of a LAN. A 401 carries the server time,
  signed with the token over the request's nonce, so a phone with a wrong clock corrects itself and a man in the
  middle cannot push a false clock onto it. Nonces are remembered in memory only, so for
  about 10 s after every (re)start all requests are refused: nothing signed before the start can be replayed. Phones whose clock is
  further ahead correct themselves from the signed 401.
- **Replies are signed too.** Every `/api/` reply carries `X-AR-Reply-Sig` = HMAC-SHA256(token,
  `reply\nNONCE\nSTATUS\nSHA256hex(BODY)`) over the nonce of the request it answers. The app verifies it
  before rendering anything and otherwise shows "reply not authentic" (a Wi-Fi man in the middle can no longer plant
  a fake "Waiting for you" item or rewrite the log). A reply is tied to one request, so it cannot be replayed to another.
  **This protects the Android app only**, whose web shell is bundled in the app. In a browser the shell itself
  (`app.js`, `sw.js`) is fetched over plain HTTP and is not authenticated, so a man in the middle can replace `app.js`
  with a version that skips the check and sends the token away: reply signing does nothing against that. In a browser
  use HTTPS (Tailscale) or, better, the Android app. A new app talking to an older server (no signature header, no
  or an older `version`) says "the PC server is out of date: update autopilot-remote" and still shows nothing.
- **Connection limits.** A new connection has 5 s to deliver its headers; at most 6 per address may be unsigned
  (8 in all). The signature is checked from the headers alone, before any body is read: a POST carries the body's
  SHA-256 in `X-AR-Body` (the signature covers it), an unsigned or wrongly signed request gets a 401 at once and the
  connection is closed, and a signed body must then arrive within 5 s and match the signed hash. When the 32 slots
  are full, any connection that has not shown a valid signature, in whatever phase, and is older than 2 s is dropped
  for a newcomer. A connection with a valid signature is never dropped, so a few addresses holding slow or idle
  sockets cannot lock the phone out.
- **Not encrypted — be aware.** Status, log text, your instructions and the session feed (your prompts and
  Claude's replies from the transcript; secrets are redacted on a best-effort basis) travel as plain HTTP on the LAN
  and can be read by someone sniffing the Wi-Fi. Replies are signed, so they cannot be changed unnoticed, and only
  a request that carries a valid signature gets a signed reply. On networks you do not trust, use Tailscale (encrypted).
- **Use the Android app rather than the browser on networks you do not control.** The browser's page code is not
  authenticated (see above). The Android app carries its
  own copy of the web app and keeps the token in its private storage; it only *calls* the computer's signed API.
  The browser/home-screen version loads its code from the computer's address (for example
  `http://192.168.1.5:8787`) and keeps the token in that address's browser storage: if the phone later joins
  another network where a different machine answers at the same address (a hotel Wi-Fi), or someone on your
  Wi-Fi spoofs the computer, that machine can serve its own page and read the token. For the browser version
  away from home, use HTTPS through `tailscale serve`; on untrusted networks, revoke with `--new-token` if in
  doubt.
- **No pairing endpoint.** The server writes `<config>/autopilot-remote/pair.html` (with `pair.js`, `style.css`,
  `vendor/qrcode.min.js` beside it) as a private local file and opens it; `/pair` and `/pair/info` do not exist,
  so a reverse proxy or tunnel cannot leak the token.
- **Throttling:** only failing signatures are counted (20 per address per 10 minutes); a valid signature is never
  locked out. At most 32 connections (8 per address), 15 s idle timeout, every connection cut after 30 s however
  slowly it sends, request body up to 16 KB, negative Content-Length refused, disk errors answered with a 500.
- **CORS:** API responses allow any origin, because the Android app calls them from its bundled page. Every API
  call needs a signature and there are no cookies, so this grants nothing to other sites (they can at most learn
  that a server answers). The web app itself is not shared cross-origin.
- **Instructions live outside the project:** `<config>/autopilot-remote/inbox/<session id>/*.msg`, one file per
  message, written atomically; at most 20 undelivered, 2000 characters each, and only once the run's flag has a
  session owner. The Stop hook delivers whole messages only, strictly in order (up to ~12000 characters per stop; from the first message that does not fit, all later ones wait for
  the next stop), keeps delivered ones as `.sent` until the next stop shows Claude saw them (sent again on each fresh turn otherwise, and only within a day of delivery) and drops a session's leftover messages once its autopilot is off. The server also removes the inbox of a session with no watched run once nothing in it has been touched for a week. Nothing inside the project is ever treated as a phone message, so a cloned repository cannot
  plant one; a linked `.claude` folder is ignored by the server and the hook.
- **Narrow write surface:** the server writes only those message files, `stop` and `paused-user` (in the projects
  you listed, only while autopilot runs; each as a new file renamed into place, never through a link). It reads the
  watched projects' autopilot state, the session transcripts it shows, `autopilot.conf` and `autopilot-usage`;
  the only programs it starts are the login-autostart tools (`reg` on Windows, `launchctl`, `systemctl --user`),
  and only for `--autostart` or to re-point an entry from an installed plugin copy (never from a clone or a test).
- **Decisions inbox:** approve / veto / explain are message files like any other (same limits and delivery). The
  server builds their text from a checked action, an id of the form `D-n` that exists in the log and your own
  note — never from log text, so a log entry cannot become words "from the user". The decision text it sends to
  the phone is read from `log.md` (at most 256 KB read, 50 items, 400 characters each, control and bidi
  characters replaced) and the app only ever sets it as text, never as HTML. Each card carries a short
  fingerprint of its text and the app sends it back: if the log entry changed (edited, renumbered) the server
  refuses with 409 and queues nothing; the queued message holds the fingerprint, not log text, and the skill
  tells Claude to do nothing when the entry no longer matches it. Typed messages that start like a request
  ("veto D-3...") are prefixed "message:" so they never pass for one.
- **A veto acts without a second confirmation on the PC:** Claude reverts or re-plans the part of the work that
  decision shaped, on the run's own branch (`git revert` or rework only; never reset or force-push), and the
  phone's confirm dialog is the consent. Whoever holds the token can therefore trigger such a rework.
- **Instructions are trusted input by design:** whoever holds the token can tell Claude what to do, exactly as
  if typing in the chat. Treat the pairing page and `~/.claude/autopilot-remote.json` like a password; `--new-token`
  revokes every phone.
- **Web app:** Content-Security-Policy allows `'self'` only (no CDN, no inline scripts, no third-party requests),
  no cookies, `X-Frame-Options: DENY`, nothing cached by the server.
- **Android app:** runs only its bundled pages (`file:///android_asset/`); every other link, the computer's own
  address included, opens in the browser; no JavaScript bridge; no backups of app data; cleartext HTTP is
  allowed because LAN servers have no certificate. Any web page or app can fire a pairing link
  (`autopilotremote://pair`), so every pairing asks for confirmation and shows the computer's address.
- **Pairing page lifetime:** the server deletes `pair.html` on Ctrl+C, SIGTERM and console close. A hard kill (for example Task Manager) cannot be caught: the page then stays until the next start overwrites it; delete it by hand or use `--new-token` if that worries you. On Windows "mode 600" does not apply:
  the files inherit the permissions of your user profile folder.
