# Hank

Hank is a fast, local-first macOS launcher built with Swift 6, AppKit, and SwiftUI. Version 0.4.1 completes and stabilizes the Phase 1–4 launcher, Accessibility, utilities, clipboard, snippets, window management, and AI foundations.

This repository targets Apple silicon and macOS 26 or later. Hank is a menu-bar agent and does not appear in the Dock or Command-Tab; Settings and AI Chat activate as ordinary windows only when opened. Data stays local and no telemetry is collected. Hank requests protected macOS access only when its related feature is explicitly invoked or enabled. Runtime networking is limited to explicit currency, weather, GIF, web-search, URL, and configured AI requests.

## Prerequisites

1. Install the current full Xcode from the Mac App Store.
2. Select it and complete first-launch setup:

   ```sh
   sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
   sudo xcodebuild -license accept
   xcodebuild -runFirstLaunch
   ```

3. In Keychain Access, choose **Certificate Assistant → Create a Certificate** and create a self-signed code-signing certificate named exactly `Hank Development`. Keep this identity stable so later TCC permissions remain attached across local builds.
4. Verify the identity:

   ```sh
   security find-identity -v -p codesigning
   ```

The generated Xcode project is checked in. To regenerate it after editing `project.yml`, install XcodeGen 2.45.4 or later and run `Tools/regenerate_project.sh`.

## Build and run

Open `Hank.xcodeproj`, select the **Hank** scheme, and run. The first launch shows a short welcome window; no permissions are requested at startup.

The installed Command Line Tools can also compile the source graph without producing a signed `.app` bundle:

```sh
swift build
swift run HankChecks
```

`HankChecks` validates fuzzy matching, deterministic frecency and favorite ordering, GRDB migrations, usage learning, stable application commands, and visible symlink indexing for Cryptex-backed system apps without XCTest. The Xcode scheme contains the full unit and UI test bundles.

## Launcher controls

| Shortcut | Action |
|---|---|
| `⌥Space` | Show or hide Hank |
| `↑` / `↓` | Move selection |
| `Return` | Open or activate |
| `⌘Return` | Open a new application instance |
| `⌘K` | Show all actions |
| `Escape` | Close actions, then close Hank |
| `Backspace` on an empty utility query | Return to the previous launcher view |

Application actions include Open/Activate, Open New Instance, Show in Finder, Copy Path, Favorite/Unfavorite, Quit, confirmed Force Quit, and confirmed uninstall with individually selected related files.

## Commands and utilities

- Type calculations directly, or open Calculator History. Return copies and Command-Return pastes.
- Search Files opens a cancellable Spotlight view with Open With, Quick Look, Finder, Terminal, copy, and confirmed Trash actions.
- Quicklinks ship with common web searches and support `{query}`, named arguments, custom schemes, files, and browser overrides.
- Clipboard History is off by default. When enabled it captures text, images, file URLs, source apps, and local Vision OCR while respecting secure/transient markers and app exclusions.
- Emoji & Symbols uses pinned Unicode 17/CLDR 48.2 data. Color tools use the native sampler and copy common development formats and palettes.
- Snippets support local placeholders, selected text through `{selection}`, and optional global expansion. Shell placeholders are disabled by default.
- Public system utilities cover power confirmations, audio/Bluetooth/Wi-Fi/display controls, Focus Shortcuts, eject, caffeinate, processes/monitoring, screenshots, screen/audio recording, Finder settings, and safe DNS-command copying.
- Small utilities include a persistent Markdown scratchpad, timers/alarms, explicit Open-Meteo weather, BYOK Giphy/Tenor, password/UUID/lorem/hash generators, Base64/JWT/URL/JSON/SQL tools, QR create/read, system Dictionary, on-device Translation, typing practice, and reduced-motion-aware confetti.

## Phase 3 accessibility and windows

- `Copy Selected Text` reads the target control through public Accessibility APIs, with a race-safe Command-C fallback when needed. Captured text stays in memory only.
- Window commands cover halves, quarters, thirds, maximize, center, 5% resizing, restore, display cycling, and best-effort Desktop switching. They always operate on the application that was active before Hank appeared.
- Settings → Windows provides reusable normalized layouts and multi-application arrangements. Each slot can match an exact bundle identifier, optional title glob, and a persistent display UUID. Missing apps, windows, or displays produce a partial report; Hank never launches missing apps.
- `Search Menu Bar` streams searchable public Accessibility menu items from the captured application, including breadcrumbs and published shortcuts.
- Accessibility is never requested at launch. The first gated command explains why access is needed and offers the native macOS prompt; settings include status rechecks and a System Settings link.

## Phase 4 AI and BYOK

- `Ask Hank AI` opens a dedicated launcher scope, while ordinary non-empty searches include an AI fallback when a ready default model exists. Responses stay visible while streaming and support Stop, Retry, Copy, and Command-Return Paste.
- `Open AI Chat` provides streaming Markdown/code blocks, local FTS history, message copy/regenerate/edit/fork/delete actions, Markdown export, provider/model switching, cancellation, token/cost estimates, and a native `@` context picker for files, PDFs, images, selected text, clipboard text, readable browser pages, screen captures, and safe command output.
- Settings → AI includes Apple's on-device model, direct Anthropic Claude, OpenAI, Gemini, Ollama, OpenRouter, Groq, Mistral, xAI, DeepSeek, Together, Fireworks, and user-defined OpenAI-compatible endpoints.
- Provider keys are device-local Keychain items, never database fields, logs, command values, or diagnostics. HTTPS is mandatory except for explicitly approved localhost/private-network endpoints.
- Custom AI commands support `{argument}`, `{selection}`, `{clipboard}`, and `{browser_tab}`, plus show, copy, paste, append, and replace-selection output modes. They inherit Hank's aliases and optional command hotkeys.
- Local AI tools are off on every fresh launch. When enabled in Chat, every file, clipboard, calendar, reminder, Brave/Tavily web-search, or safe command request displays its exact arguments and requires a one-time approval.

## Local data

- Database: `~/Library/Application Support/Hank/Hank.sqlite`
- Application index: `~/Library/Caches/Hank/ApplicationIndex.json`
- Icon cache: `~/Library/Caches/Hank/AppIcons/`
- Clipboard images: `~/Library/Application Support/Hank/Clipboard Images/`
- Captures: `~/Pictures/Hank Captures/`
- Screen recordings: `~/Movies/Hank Recordings/`
- Audio recordings/transcripts: `~/Music/Hank Recordings/`
- AI provider configuration, conversations, messages, and attachment metadata: `~/Library/Application Support/Hank/Hank.sqlite`
- Reusable AI file/image attachments: `~/Library/Application Support/Hank/AI Attachments/`
- Local rotating logs: `~/Library/Application Support/Hank/Logs/`
- AI API keys: macOS Keychain service `com.piranav.Hank.ai`

The app has no telemetry. GRDB is the only third-party runtime dependency and is pinned to 7.11.1.

See [Architecture](Documentation/ARCHITECTURE.md), the [manual acceptance checklist](Documentation/MANUAL_TEST_PLAN.md), and the [technical beta guide](Documentation/BETA.md) for implementation, verification, signing, and Gatekeeper details. Hank is licensed under the [MIT License](LICENSE).
