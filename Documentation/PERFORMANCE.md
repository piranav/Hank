# Hank performance validation

Hank emits Points of Interest signposts for the latency-sensitive paths:

- `HotKeyToFirstFrame`
- `LocalSearch`
- `FileSearch`
- `ClipboardPoll`
- `AXWindowAction`
- `AXMenuSearch`

The launcher’s optional performance HUD can be enabled in **Settings → About → Engineering**. It reports the most recent hotkey-to-frame and local-query measurements without starting a background sampler.

The checked-in capture plan is `Tools/HankPerformance.xctraceplan.plist`. It pins
the available Instruments Time Profiler template, capture length, and the Hank
signposts that must be inspected. Build the Debug scheme and run:

```zsh
./Tools/record_performance.sh
```

The script records for 30 seconds with Apple’s Time Profiler template. Exercise
the launcher and scoped utilities while it is recording, then inspect the Hank
Points of Interest and validate:

- warm launcher: under 80 ms;
- local query: under 16 ms;
- file results: under 250 ms;
- window action: under 100 ms;
- first menu result: under 250 ms;
- idle CPU: under 0.2%;
- idle resident memory: under 150 MB.

Trace bundles are intentionally ignored by Git and can contain process metadata. Do not attach them to a public issue without reviewing them.
