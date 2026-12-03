# Changelog

## 0.3.0 - 2026-12-03

### Added

- The 3D view on a web page (pause hook contract section 10). In an HTML5 build the view provider registered with `ravensight.setPlaytestViewProvider(fn)` is published on a page a playtest runner marked (`window.__RAVENSIGHT_PLAYTEST__` is an object), as the non-enumerable `window.__ravensightView3d()`, which answers the encoded view or `null`, updated on `ravensight.update` whenever it changed. A player's page is never marked, so nothing is defined there. Defold's only bridge to the page is `html5.run`, which evaluates text: the SDK hands it fixed code with the view as a JSON string literal; a page whose policy refuses `eval` gets nothing. Off with `playtestControl = false`. New module `ravensight/playtest_web.lua`; conformance with the `web` section of `spec/pause-hook-vectors.json` in `luajit spec/run.lua`, and the code run in a real JavaScript engine by `node test/web-publish.mjs`.
- Game frames for the playtest, off until the game asks for them. Defold has no Lua call that reads the rendered frame, so `ravensight.setPlaytestFrameProvider(fn)` registers the game's own source (a native extension, for example): `fn(callback)` calls `callback(pngBytes, width, height)` at once or later, or `callback(nil)`. With a time handler registered the hello lists `frame` last, and a runner's capture is answered with the PNG in base64 chunks (Defold's `crypt.encode_base64` when the engine has it); a picture handed back later goes out on the next `ravensight.update`. It works while the runner holds the game paused and runs no game time. A picture that is empty, over 16,384 pixels on a side or 16 MB, late by more than 2 seconds, or a provider that raises an error is sent as no frame. Only the local runner that launched the game reads it; nothing is sent to Ravensight. Conformance with the `frame` section of `spec/pause-hook-vectors.json`.
- A 3D view for the playtest, off until the game asks for it. `ravensight.setPlaytestViewProvider(fn)` registers a function that returns the camera (position, forward, up, obstructed), the player body (optional), the level's bounds (optional) and the game's own pause, in metres with Y up, or `nil` for no 3D view right now. With a time handler registered, the hello then lists `view3d`, and a runner's `state` request with `{"view3d": true}` gets the view, checked and capped first (numbers rounded to 3 decimals, names cleaned and cut to 64 characters, a view with a number that is not finite or above 1,000,000 sent as `null`). A provider that raises an error answers `null` and never fails the request. Only the local runner that launched the game reads it; nothing is sent to Ravensight. JSON numbers from the pause hook are now written in their shortest exact form. Conformance with the `view3d` section of `spec/pause-hook-vectors.json`.
- Playtest time control (the pause hook). When a playtest runner launches a desktop build with `RAVENSIGHT_PLAYTEST_CONTROL`, `RAVENSIGHT_PLAYTEST_TOKEN` and `RAVENSIGHT_PLAYTEST_RUN_ID`, the SDK connects to the runner on `127.0.0.1` from `ravensight.update`, and the two prove to each other that they hold the launch's secret (a mutual HMAC-SHA256 challenge; the secret never crosses the socket) before the game obeys anything. The runner can then pause, slow down or advance the game's clock. The game multiplies its `dt` by `ravensight.playtestTimeScale()` and registers `ravensight.setPlaytestTimeHandler(fn, unscaledTimeStops)`; without a handler the hello advertises no capabilities and the game is played in real time as before. A pause always ends on its own (the watchdog, 30 seconds by default) and a lost runner resumes the game at once. Needs no key, sends no analytics, and is off on HTML5, on mobile, without the variables, or with `playtestControl = false`. New module `ravensight/playtest_control.lua` (the same file as the LÖVE SDK's); conformance with the shared `spec/pause-hook-vectors.json`, in `luajit spec/run.lua` and in the engine job.
- The pause hook's hello says `pause_mode: "none"` (with `unscaled_time: "unknown"` and no capabilities) when the game registered no handler, and a pause that times out or loses the runner always ends: the game runs again even if its handler refuses, and the `auto_resumed` notification says `handler_refused`.
- On Windows the device id and the playtest handshake challenge come from the system generator (`RtlGenRandom` through LuaJIT's `ffi`) instead of a hash of time and process state; the hash stays only as the last resort.

## 0.2.1 - 2026-11-29

Scrub contract version 8 (from version 6), on automatic captures before
they are queued. No API change for games.

### Fixed

- An email address glued to the end of one already scrubbed (`a@b.com_c@d.com`) becomes `[email]` too.
- A run of 32 or more letters, digits and `+ / = _ -` is now `[token]` with or without a digit, unless it is a name or a path. A word part is lowercase, CamelCase or an acronym of up to 6 capitals or digits, always under 32 characters, with digits only as one run of at most 4 at its end (`slot2`, `Level2`, `2026`), and an all-caps part with a digit is at most 3 characters (`UE5`, `X86`). A name has no digit and no `/`, is made of words, and is followed by `(` or ` (`, or comes right after `.` or `::`. A path has every piece under 32 characters and made of words, and starts with `/` or is followed by a real file extension. The cost: a long name with no call or member context, a request message's path and a relative folder with no extension become `[token]`. Scrubbing wins on doubt.
- A URL loses its userinfo up to the last `@` before the path, a home folder name may be empty (`C:\Users\/...` becomes `~/...`), and a Windows home folder is found after any character (`1C:\Users\ann` becomes `1~`), as on the server.
- A web address loses its query and fragment even when it is joined to the word before it (`1.https://`, `-https://`, `9https://`, `x_https://`, a letter outside ASCII before it), and a web address inside another web address's path loses its `user:password@` too. These run as two last passes, after every other rule, so they only ever remove more.
- A query or fragment runs through `(` and `)`, and white space everywhere is the server's set, including the no-break space and the ideographic space.
- IPv6 short forms (`::1`, `[::1]:3000`, `fe80::1`) become `[ip]`, and so does an IPv4 address written as IPv6 (`::ffff:1.2.3.4`, `::1.2.3.4`), as one `[ip]`.
- `Bearer`, token-shaped strings, `gt_` keys and IP addresses right after a letter outside ASCII are still scrubbed.
- Every rule is a single scan of the text: the server's timing cases (100,000 characters each) scrub in well under 3 seconds. Some inputs took minutes before.

## 0.2.0 - 2026-11-19

Needs a Ravensight server with `POST /identify` and `identify.salt` on the
session answer; until then identify sends nothing.

### Added

- `ravensight.identify(accountId)`, `ravensight.resetIdentity()` and `ravensight.isIdentified()` for games with their own login. Only a salted hash of the id (`accountHash`, HMAC-SHA256 keyed with the game's salt from the session answer) is sent, with the session token, once per session; the raw id is never sent or saved and is held in memory only until the salt is known. The hash is saved as `ravensight_identity` beside the device id, in the save folder or the engine's browser storage on HTML5. A value that is not a string or whole number, is empty, is over 256 bytes of UTF-8 or contains `@` is refused (`false` and the reason, one warning). A different account first resets the identity, which also switches to a fresh device id; `resetDeviceId()` alone keeps it. A failed or refused request is tried again at the next session, never in a loop; a second `no_session` answer in a row stops identify until `resetIdentity()`. Without a key, with `enabled = false`, before an opt-in yes or in a playtest run nothing is saved or sent, and opting out deletes the saved hash.
- `ravensight.setCampaignLink(linkId)` passes a Ravensight campaign link on from the address a game was opened with. A link id (24 hex characters, sent lowercased) goes as `campaignLink` on the next session the SDK opens for its own player, never in a playtest run, and is cleared only when that session answers with a token; a call before `init` goes with the first session. Returns `true`, or `false` and `"invalid_link"`. Memory only, with the same consent and key rules as everything else. An HTML5 build reads `rs_link` from the page address itself, once, at `init`.

### Changed

- The README opens with a preview line saying what has and has not been verified, and installs from the public repository's `v0.2.0` tag. CI runs nightly on weekdays and on demand, not on pushes or pull requests, and a pre-push hook in `.githooks` runs the specs before every push.

## 0.1.0 - 2026-11-06

First release.

### Added

- The shared error queue rules: gameplay before captures in every batch;
  a capture evicts only the oldest capture, never gameplay or the batch in
  flight; `rs_trail` is never persisted; opt-out and reset delete persisted
  captures and temporary files. Scrub vectors at version 6 (home folder
  names with spaces, `Documents and Settings`).

- Sessions, batched events and the saved queue (version 2 format, one file
  per ingest key, atomic writes, origin per session, 500 events, 89 days).
- `game_started` at the real start and `game_exited` on quit, each once;
  the mobile background rule with its marker on iOS and Android.
- Gzip bodies from 1,024 bytes, HMAC-SHA256 signed batches when the session
  signs, `rs_event_id` on every event, the delivery response table and
  backoff with jitter.
- Status reasons (`getStatusReason`, `status_changed`) and the invalid key
  stop with one warning.
- Opt-out and opt-in consent, `resetDeviceId`, the playtest path.
- Typed events, `trackError` and automatic error capture (Lua errors and the
  engine's native crash dump) with on-device scrubbing and per-session
  limits.
- Ads and attribution helpers, remote config with experiment exposure.
- Specs under LuaJIT and inside the Defold engine, with a live wire test.
