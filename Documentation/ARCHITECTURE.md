# Hank 0.4.1 Architecture

Hank keeps the app target intentionally thin and splits the launcher into local Swift packages:

- **HankKernel** owns Sendable command/action/provider values, scoped navigation contracts, revision-tagged search batches, the actor-isolated registry and dispatcher, ranking, learning, and raw key-code hotkeys.
- **HankStore** owns local paths and fifteen forward-only GRDB migrations for launcher learning, customizations, clipboard/FTS, calculator history, quicklinks, emoji/colors, snippets, layouts, AI state, utility documents/timers, provider controls, and ordered AI message parts. Before the first v12+ migration it creates a SQLite backup and never silently resets failed data.
- **HankBuiltins** owns application indexing, utility providers, Phase 3 command descriptors, and public system-utility discovery.
- **HankAX** owns all live `AXUIElement` references inside one actor and exports only Sendable snapshots and opaque session tokens. It performs selection reads, coordinate conversion, window mutation/restore, layout placement, and cancellable menu traversal.
- **HankWindowing** owns the reusable `NSPanel`, focus restoration, Carbon hotkey registration, recorder control, and `os_signpost` instrumentation.
- **HankUI** owns the AppKit search field/table, scoped navigation stack, action navigation, settings/onboarding, theme tokens, and deterministic Hank artwork.
- **HankPermissions** models Input Monitoring, event posting, screen recording, microphone, speech, and per-app Automation independently without startup prompts.
- **HankEvents** owns listen-only event taps, keyboard-layout translation, timeout recovery, and the constant-time snippet expansion buffer.
- **HankSecrets** owns device-local, non-synchronizing Keychain credentials. Secret values never enter Sendable command values or SQLite.
- **HankAI** owns provider-neutral messages, models, streaming events, endpoint/redirect policy, direct Claude/OpenAI/Gemini adapters, compatible-provider/Ollama adapters, Apple Foundation Models, SSE/NDJSON transport, and authorization-gated local tool dispatch.
- **HankApp** wires the actors and `@MainActor` UI together, preserves captured target-application context, and implements system-facing command executors, selection transactions, and menu caching.

## Data flow

1. The cached application snapshot is loaded immediately, followed by an asynchronous filesystem rebuild.
2. Application records and provider roots become immutable `CommandDescriptor` values.
3. Root queries use the ranker; scoped queries are cancelled and tagged with monotonically increasing revisions so stale batches are rejected.
4. The AppKit table receives `[RankedResult]` on the main actor and preserves query/selection in navigation frames.
5. Selecting an action sends its identifier to the actor-isolated dispatcher; executable closures never live inside Sendable command values.
6. Accessibility commands retain the pre-launch target as a Sendable PID/bundle snapshot. Live AX objects never cross the `HankAX` actor boundary.
7. AI calls resolve provider credentials from Keychain only at invocation time, stream provider-neutral deltas to the active UI, and persist completed local history without persisting credentials.

## Window semantics

The command bar is one prewarmed `.nonactivatingPanel` reused for the app lifetime. It joins all Spaces, supports full-screen auxiliary presentation, does not participate in window cycling, and sets `sharingType = .none`. Hank captures the frontmost application before presentation and only activates itself as a fallback when the panel cannot become key. That captured application is restored on dismissal when the fallback was needed.

The `--allow-capture` launch argument exists solely for visual development and changes the panel to `.readOnly`; normal builds remain excluded from system captures.

## Search and ranking

Matching is a fuzzy subsequence score with consecutive-character, word-boundary, and title-prefix bonuses. Keywords are discounted. Settings expose normalized unique aliases and optional Carbon hotkeys for commands. Stored use count and recency apply a decayed multiplier, while exact normalized query selections receive a hard learning boost. Ties resolve by localized title and stable command ID.

An empty query shows only favorites and previously used commands. A fresh installation intentionally displays a short prompt until the user types.

## Concurrency, permissions, and safety

The registry, dispatcher, ranker, indexer, usage repository, providers, permission center, Accessibility service, AI service, tool registry, and snippet renderer isolate mutable work. UI and AppKit objects stay on `@MainActor`. Clipboard writes carry transient markers, image bodies live outside SQLite, OCR feeds an FTS5 index, and the shared pasteboard transaction path uses change-count race protection. Selection content is never persisted by selection commands. AX sessions have bounded traversal, cycle detection, timeouts, cancellation, and activation-based invalidation. AI provider keys are device-local Keychain items; provider endpoint redirects must remain same-origin; unencrypted custom endpoints are limited to explicitly approved local/private-network hosts; and every local-data tool call requires one-time approval. Destructive actions are explicit and confirmed, and automated tests use catalogs/injected backends instead of executing them. The app remains unsandboxed and hardened, uses public APIs, has no privileged helper, no telemetry, and never requests permission merely because Hank launched.
