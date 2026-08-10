# Hank 0.4.1-beta.1

This technical beta completes and stabilizes Hank's Phase 1–4 feature set.

Highlights include menu-bar-agent behavior; double-tap modifier shortcuts; deeper calculator, snippet, process, hardware, caffeinate, Accessibility, window, layout, and menu handling; OpenAI API-mode/proxy/header controls; resilient inline Quick AI; native Markdown AI Chat with branching and `@` context; confirmation-gated calendar, reminder, and BYOK web-search tools; attachment-part persistence with sensitive memory-only contexts; and the local small-utility catalogue.

The database migrates forward through v15 and creates `Hank.pre-v12.backup.sqlite` before the first completion migration. Existing Phase 1–4 command IDs and local data remain intact.

Known distribution limitation: this build is self-signed and unnotarized. Read `Documentation/BETA.md` before installing or replacing an existing TCC-authorized build.
