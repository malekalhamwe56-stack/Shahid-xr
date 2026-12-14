# Shahid XR

An independent iPhone app for VITURE Beast XR glasses: a cinema, streaming browser and workspace for the glasses, with picture, video AI, audio and language processing that all run on the iPhone. Swift, SwiftUI, Metal and Apple's on-device frameworks; one Apache-2.0 depth model. Arabic and English.

**Status:** all 49 features have code: 40 built and 9 partial where iOS or the hardware sets a limit, see [docs/FEATURE_MATRIX.md](docs/FEATURE_MATRIX.md). Every push compiles the app, runs 40 core and shader tests, and opens every screen and plays a test video in the iOS simulator. **Nothing has been tested on a real iPhone or on the glasses yet**, and the simulator has no Neural Engine, so upscaling, frame generation, temporal noise and depth only run on a device.

## What is in the app

- **Picture (GPU):** curves, colour wheels, hue bands, LUTs, sharpening, face detail, local contrast, block/banding/scratch cleanup, grain, presets, before/after, calibration patterns.
- **Video AI (Neural Engine):** VideoToolbox super resolution, frame generation and temporal noise filtering; Vision stabiliser, faces and scene analysis with an automatic director; Depth Anything V2 for 2D to 3D.
- **Cinema:** virtual room with a curved screen and lighting from the video, 360/180 video, 3D formats, environments from a description or Image Playground.
- **Audio and language:** equaliser, dialogue boost, spatial audio, on-device subtitles and translation, dubbing with iOS voices, live translator.
- **Assistant:** Arabic/English voice and text commands, film companion, visual memory.
- **Processing queue:** saves upscaled, smoothed, cleaned and stabilised copies on the phone.
- **Control and sharing:** hand gestures, game controllers, keyboards, SharePlay, status overlay, multi-panel workspaces, performance test.

## What iOS or the hardware does not allow

- Processing the picture of Netflix, Disney+, Prime Video or any protected video. They open in their own apps; the glasses mirror the iPhone.
- Reading the glasses' sensors or changing their settings: VITURE publishes no iOS SDK. Their own 3DoF works; the app uses AirPods or iPhone motion.
- More than one external screen, true HDR output, copying actors' voices, eyesight correction.

## Docs

- [TestFlight setup (العربية)](docs/TESTFLIGHT.md)
- [Device test checklist](docs/DEVICE_TESTS.md)
- [Architecture and dependencies](docs/ARCHITECTURE.md)
