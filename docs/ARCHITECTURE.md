# Architecture

```
Core/            Swift package without UI, tested on every push: picture maths and LUTs, presets,
                 uniforms shared with the shaders, spatial maths, scene analysis and auto director,
                 subtitles, audio filters, assistant commands, memory search, job queue,
                 performance governor, feature table
App/Engine       Metal: picture pass, stage (flat, SBS 3D, depth 3D, room, 360/180, overlays),
                 VideoToolbox enhancer, frame source, render hub
App/AI           scene and depth workers, intelligence settings, benchmark
App/Spatial      environments, room, head look (finger, AirPods, iPhone motion)
App/Media        audio processing tap and spatial audio
App/Language     speech to text, translation, subtitles, dubbing
App/Assistant    commands, Apple Intelligence model, film companion, visual memory
App/Control      controllers, keyboards, remote commands, hand gestures
App/Social       SharePlay
App/Export       two-pass exporter and processing queue
App/Workspace    multi-panel workspaces on the glasses
App/Display      external display scene and overlays
App/Player       library and playback
App/Streaming    browser
App/UI           SwiftUI screens
```

Video path: `AVPlayerItemVideoOutput` → optional VideoToolbox stages (temporal noise → super resolution → frame generation) and Vision stabiliser, 0.12 s ahead → one Metal picture pass into a 10-bit texture with a 33³ LUT → stage renderer → `MTKView` on the glasses and a preview on the phone. Each frame is processed once for both views. The performance governor turns stages off by heat, Low Power Mode and memory warnings, and the user picks a processing profile.

## Dependencies and licences

Apple frameworks only. One model: Depth Anything V2 Small (Apache-2.0), converted to Core ML by Apple, downloaded at build time from a pinned revision by `tools/fetch_models.sh` and not stored in the repository. The icon is original artwork (`tools/make_icon.py`).

No server and no secrets in the app. Film information comes from Wikipedia only when the user asks.

"Shahid" is also the name of MBC Group's streaming service. Review the name before a public release.
