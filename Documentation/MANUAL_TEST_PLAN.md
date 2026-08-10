# Hank 0.4.1 Beta Manual Acceptance Checklist

Run these checks from a signed Xcode Debug build. Use the current M1/8 GB Mac with both the internal display and ultrawide connected.

## Launcher and focus

- Launch Hank for the first time and confirm the welcome window explains `⌥Space`, local storage, menu-bar recovery, and Launch at Login without showing a permission prompt.
- Invoke Hank from a normal app, a full-screen app, and each display. Confirm the panel appears on the display containing the pointer without switching Spaces.
- Press Escape and click into another app. Confirm Hank dismisses and does not steal focus back after a deliberate app switch.
- Repeat show/hide 100 times, then invoke after a long idle period. Confirm the same panel instance remains responsive.
- Confirm Hank does not appear in the Dock or Command-Tab, while its menu-bar item, Settings, AI Chat, launcher command, and Quit paths remain available.

## Search and actions

- Search by full name, prefix, initials, punctuation, case, and a keyword/bundle identifier.
- Confirm arrow keys move selection, Return activates the selected app, and Command-Return opens a new instance.
- Open Command-K and execute Show in Finder, Copy Path, Favorite, Quit, and Force Quit.
- Confirm Force Quit presents a clear unsaved-work warning and Cancel leaves the app running.
- Favorite an app and use another app several times. Reopen Hank with an empty query and confirm favorites appear before recents.
- Repeat an exact query and choose a lower result several times; confirm query learning moves it to the top.
- Install, rename, and remove a test `.app` under `~/Applications`; confirm FSEvents refreshes results without restarting Hank.

## Settings and recovery

- Record a non-reserved hotkey, restart Hank, and confirm it persists by raw key code.
- Attempt `⌘Space` and a conflicting registered shortcut; confirm the old hotkey remains active and the menu-bar item remains visible.
- Toggle menu-bar visibility while a valid hotkey exists; confirm Settings and Quit remain searchable commands.
- Toggle Launch at Login and verify the state under **System Settings → General → Login Items**.
- Change theme, text size, and panel size; close Settings, reopen Hank, and verify persistence.
- Open the Spotlight shortcut settings link. Enable one double-tap modifier,
  grant Input Monitoring only when asked, test slow taps/chords, then disable it.
- Enable the performance HUD and export diagnostics. Confirm the export contains
  no API keys, clipboard/selection contents, AI prompts, or attachment bodies.

## Performance

- In Settings → About, confirm index count and last hotkey/query timings update.
- Inspect `HotKeyToFirstFrame` and `LocalSearch` signposts in Instruments.
- Acceptance targets: first frame under 80 ms after warmup, local results under 16 ms, idle resident memory under 150 MB, and idle CPU under 0.2%.

## Scoped utilities

- Enter arithmetic, percentages, units, dates/time zones, and number bases at root. Confirm Return copies, Command-Return pastes, and Calculator History can restore an expression.
- Enter a currency expression while online, then retry offline. Confirm the cached result and ECB rate date are shown.
- Open Search Files, type rapidly, and confirm only the newest query appears. Exercise Open With, Quick Look, Get Info, Terminal, Copy File, and cancel the Trash confirmation.
- Open Quicklinks, test `{query}` and a named-argument form, browser override, custom scheme, and Create from Current Browser Tab. Confirm Automation is requested only for that browser action.
- Enter a utility scope, then press Backspace on an empty query to return. Confirm Escape closes actions first and then the whole launcher.

## Clipboard, emoji, color, and snippets

- Confirm Clipboard History begins disabled. Enable it, copy text/image/file content, search image OCR, pin/edit/delete items, and verify seeded password-manager exclusions.
- Copy content marked transient or concealed and verify it never appears. Paste an item, replace the clipboard immediately, and verify Hank does not overwrite the newer content during restoration.
- Search emoji names/keywords and skin-tone variants; test paste, copy, shortcode, and recents. Sample a color and test every copy format and palette action.
- Create snippets with each supported placeholder. Confirm `{selection}` captures from the application active before Hank appeared and `{shell}` requires both the global warning and save confirmation.
- Enable global expansion and validate delimiter behavior, reset keys/mouse/app switches, per-app exclusion, argument form, cursor placement, secure-input suppression, and event-tap recovery.

## System utilities and permissions

- From Advanced settings, confirm all permission states and media folders are visible and no permission prompt appeared at startup.
- Exercise only reversible utilities during normal testing: audio device/volume, dark mode, Finder hidden files, caffeinate, monitoring, screenshot, recording pickers, and safe DNS-command copy.
- Validate power, Trash, force-quit, uninstall, display rollback, eject, and Wi-Fi failure/approval paths deliberately. Cancel every destructive confirmation unless the target is disposable.
- Start and stop an audio recording. Optionally choose on-device transcription and confirm microphone and speech permissions are requested separately and the `.caf`/`.txt` files are local.

## Accessibility and selected text

- Remove Hank from Accessibility privacy settings, relaunch, and confirm no prompt appears. Invoke `Copy Selected Text`; confirm Hank shows its inline explanation before macOS prompts.
- Choose Not Now and confirm only that command is cancelled. Invoke again, grant access, return to Hank, and confirm the pending command resumes without retyping the query.
- Test selected text in TextEdit, Safari, Xcode, and an Electron app. Confirm AX capture works where exposed and the Command-C fallback preserves the previous clipboard.
- Replace the clipboard during fallback and confirm Hank never overwrites the newer value. Confirm clipboard history does not capture Hank's temporary copy.
- Test no selection, a password/secure-input field, a closed target app, and an unsupported control. Confirm each produces a specific message and no captured text is stored.

## Windows and displays

- From a resizable standard window, run every half, quarter, third, maximize, almost-maximize, center, larger/smaller, and restore command. Confirm sheets, dialogs, minimized, and full-screen windows are rejected clearly.
- Run commands through root search, an alias, and a per-command global hotkey. Confirm each targets the application active before Hank appeared.
- Move a window next/previous across both displays and confirm normalized size/placement is retained, wrapping in both directions.
- Run next/previous Desktop. Confirm the Control-arrow fallback works when the matching Mission Control shortcuts are enabled and reports its best-effort nature otherwise.

## Layouts and application menus

- In Settings → Windows, create, duplicate, rename, preview, edit exact normalized fields, and delete a layout. Confirm invalid regions and duplicate normalized names cannot be saved.
- Create a multi-app arrangement with exact bundle IDs, title globs, overlaps, and display UUIDs. Test multiple windows from one app and confirm one window is never assigned twice.
- Disconnect a saved display and close one matched app. Confirm available windows still move, the target display is used as fallback, no missing app launches, and Hank stays open with a concise report.
- Open `Search Menu Bar` in Finder, Xcode, and an Electron app. Confirm results stream without blocking typing, show breadcrumbs/shortcuts, and execute only against the captured app.
- Toggle disabled items and lazy menu population in Advanced settings. Confirm disabled items are off by default and unsupported Electron apps show a clear empty-state explanation.
- Use Instruments to inspect `AXWindowAction` and `AXMenuSearch`. Target under 100 ms for standard window actions and under 250 ms for first menu results.

## AI, Claude, and BYOK

- Confirm first launch performs no AI network request and shows no AI permission prompt. Open Settings → AI and verify Apple on-device, Claude, OpenAI, Gemini, Ollama, the external BYOK presets, and custom compatible-provider creation.
- Save a disposable Claude key. Confirm it appears as a device-local `com.piranav.Hank.ai` Keychain item and never appears in `Hank.sqlite`, Console logs, diagnostics, or command values. Test, refresh models, choose a model, restart Hank, and verify the key/model remain available.
- Test an invalid key, rate limit, unavailable model, provider overload, offline connection, malformed response, and same-origin redirect rejection. Confirm each produces a useful message without exposing request credentials.
- Open `Ask Hank AI`, type a query, and confirm text streams in Hank, Escape/Close works, and Copy writes the complete answer. Confirm the root AI fallback appears only when an enabled provider has a default model and required credential.
- Open AI Chat and test new/search/delete history, provider/model switching, stop, multi-turn context, token totals, and attachments for text files, PDF, image, selected text, clipboard, current browser tab, and interactive screen capture.
- Create commands using `{argument}`, `{selection}`, `{clipboard}`, and `{browser_tab}`. Test show/copy/paste/append/replace-selection, alias, favorite, and optional command hotkey behavior.
- Enable Chat tools. Confirm every file-search, file-read, and clipboard-history request shows exact arguments and an Allow Once/Deny dialog; denying runs no handler. Confirm tools are off again in a fresh launch.
- Configure Ollama or a custom local provider. Confirm plain HTTP is rejected for public hosts and works only after explicit approval for localhost/private-network hosts.
- For OpenAI, exercise Automatic, Responses, and Chat Completions API styles.
  Verify organization/project IDs, timeout, public/secret headers, and HTTP,
  HTTPS, and SOCKS proxy controls; confirm secret values remain Keychain-only.
- In Quick AI, exercise Stop, Retry, Copy, and Command-Return Paste. Confirm the
  launcher remains visible for success, cancellation, malformed streams, HTTP
  errors, and offline failures, and shows token/cost data only when known.
- In AI Chat, verify fenced-code highlighting/copy, regenerate, edit/resend,
  fork, delete, Markdown export, conversation FTS, preset default contexts, and
  preset JSON import/export.
- Type `@` and test the native picker plus its accessible menu alternative.
  Confirm model capability gating, live token estimates, oversized-request
  blocking, browser redirect/size/time limits, and memory-only clipboard and
  selection bodies.
- Confirm `@command` lists only capture-safe, non-destructive textual commands.
  Exercise calendar lookup, confirmed reminder creation, and BYOK Brave/Tavily
  search; every exact tool call must still require Allow Once/Deny.

## Small utility catalogue

- Edit and reopen the Markdown scratchpad. Restart Hank and confirm its one
  local document is preserved.
- Create 15-minute, 30-minute, one-hour, custom, and indefinite timers/alarms.
  Confirm notification access is requested only on first use, active countdowns
  appear in the menu bar, survive restart, and can be cancelled.
- Invoke weather, Giphy, and Tenor searches explicitly. Confirm there are no
  background requests and GIF credentials remain device-local Keychain items.
- Exercise password, UUID, lorem, SHA-256/SHA-512, legacy hash, Base64, JWT,
  URL, JSON, SQL, and QR transforms with invalid as well as valid input. Confirm
  JWT and legacy hashes remain clearly labeled with their security limitations.
- Read a QR from the clipboard/selected image, look up a Dictionary definition,
  run an on-device translation, and complete typing practice. Confirm reduced
  motion suppresses confetti motion and the overlay never intercepts clicks.

## Beta artifact verification

- Run `Tools/build_beta.sh` with the trusted `Hank Beta` identity. Confirm the
  generated app is arm64-only, hardened, has no `get-task-allow` entitlement or
  LLVM coverage runtime, and reports version `0.4.1` build `5`.
- Verify `SHA256SUMS.txt`, the DMG checksum, strict code signature, entitlements,
  and expected Gatekeeper rejection for this self-signed, unnotarized beta.
