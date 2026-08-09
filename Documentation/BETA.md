# Hank 0.4.1 technical beta

Hank targets arm64 Macs running macOS 26 or later. This beta is self-signed for personal and invited technical testing; it is not notarized by Apple.

## Trust and Gatekeeper

A self-signed build does not provide the public trust chain of an Apple Developer ID. macOS may block a downloaded build even when its checksum is correct. Technical testers should verify the published SHA-256 checksum first, then Control-click Hank, choose **Open**, and confirm the one-time Gatekeeper exception. Do not disable Gatekeeper globally.

TCC grants such as Accessibility, Full Disk Access, Screen Recording, Microphone, Speech, Calendar, Reminders, and Automation are tied to Hank's code signature and path. Replacing the app with a differently signed build can require removing the prior Hank entry from System Settings and granting it again. Hank requests each permission only when its feature is invoked.

## Local signing identities

- Debug builds use the stable self-signed `Hank Development` identity.
- Release artifacts must use a separate stable self-signed `Hank Beta` identity.
- Public distribution outside this technical beta requires an Apple-issued Developer ID Application certificate and notarization.

Verify a built app before running it:

```zsh
codesign --verify --deep --strict --verbose=2 Hank.app
codesign --display --entitlements :- Hank.app
spctl --assess --type execute --verbose=4 Hank.app
```

`spctl` is expected to report that an unnotarized self-signed public download is not accepted. That limitation is intentional and must not be represented as notarization.

After both identities are installed and trusted, create the release bundle with:

```zsh
./Tools/build_beta.sh
```

The script produces the DMG, ZIP, SHA-256 checksum file, and signature/
entitlement report under `Release Artifacts/`. It refuses to package a build
that is not arm64-only, contains `get-task-allow`, includes LLVM coverage
instrumentation, or fails strict signature verification.

## Privacy boundaries

Hank has no telemetry. Clipboard capture, shell snippets, and AI tools start disabled. Clipboard/selection AI attachment bodies remain memory-only. Credentials are device-local Keychain items. Redacted diagnostics omit Keychain values, clipboard contents, selected text, AI prompts, and attachment bodies.

## Feedback

Include the Hank version/build, macOS version, reproduction steps, and the redacted diagnostics JSON from **Settings → About**. Review diagnostics before sharing them. Never attach the SQLite database, Keychain export, clipboard image folder, AI attachment folder, or raw Instruments traces to a public issue.
