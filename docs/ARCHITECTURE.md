# Architecture

```
Core/            Swift package without UI: tabs, history, workspaces, screen layout,
                 picture settings, performance governor, feature registry (tested)
App/App          app, scenes, shared state
App/Engine       Metal shader, renderer, video frames, test patterns
App/Display      external display window and its contents
App/Player       video library and playback
App/Streaming    web views, browser state, remote-control scripts
App/UI           SwiftUI screens
Support/         Info.plist, export options
.github/         build, tests, simulator run and TestFlight upload on macOS runners
```

Video path: `AVPlayer` → `AVPlayerItemVideoOutput` (Rec. 709 BGRA) → `CVMetalTextureCache` (no copy) → one fragment shader (denoise, sharpen, alignment, colour) → `MTKView` on the glasses and a preview on the phone.

One `AppState` holds the services. Views and both displays read it directly.

## Dependencies and licences

Apple frameworks only. No third-party code, models or LUTs. The icon is original artwork (`tools/make_icon.py`).

"Shahid" is also the name of MBC Group's streaming service. Review the name before a public release. Service names in the app are used only to open those services.

## Milestones

1. **Now:** green build, TestFlight, device test checklist.
2. Fix what the device tests show (external display hand-back, frame pacing, service links).
3. Picture: curves and HSL, temporal denoise, subtitles for local files.
4. On-device AI: super resolution and depth (2D to 3D), after measuring the frame budget.
5. Cloud GPU backend: needs a server budget and account decisions.

Social rooms, assistant, companion, dubbing and environments come after these.
