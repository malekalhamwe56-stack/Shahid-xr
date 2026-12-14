# Shahid XR

An independent iPhone app for VITURE Beast XR glasses: a streaming browser and a video player with a Metal picture pipeline. Swift and SwiftUI, no third-party dependencies. Arabic and English.

**Status:** first increment. Every push runs the core and shader tests, and opens each tab and plays a test video in the iOS simulator. Nothing has been tested on a real iPhone or on the glasses yet. 1 of the 49 planned features is built, 16 are partial, 1 is blocked by iOS and 31 are not started: see [docs/FEATURE_MATRIX.md](docs/FEATURE_MATRIX.md).

## What works in the code

- **Streaming Hub:** in-app browser with tabs, favorites, history, session restore, saved workspaces, full screen, service shortcuts.
- **Glasses screen:** a browser tab or your video on the connected display, with the iPhone as remote and pointer.
- **Cinema:** import videos from Files or Photos, resume position, screen size/position/aspect, side-by-side and top/bottom 3D.
- **Picture:** colour, sharpness, noise filter, presets, before/after, red/blue alignment and test patterns.

## What iOS does not allow

- Changing the picture of Netflix, Disney+, Prime Video or other protected video. Watch them in their own apps; the glasses mirror the iPhone.
- Controlling the glasses' hardware or reading their head tracking: VITURE publishes no iOS SDK.
- Several independent windows on the glasses.

## Docs

- [TestFlight setup (العربية)](docs/TESTFLIGHT.md)
- [Device test checklist](docs/DEVICE_TESTS.md)
- [Architecture, dependencies and milestones](docs/ARCHITECTURE.md)
