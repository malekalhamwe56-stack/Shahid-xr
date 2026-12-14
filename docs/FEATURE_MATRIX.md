# Shahid XR feature matrix

Generated from the same table as the in-app feature status screen (More → Settings → Feature status). Everything runs on the iPhone; there is no server. No feature has been tested on an iPhone or on the glasses yet: "built" means the code exists, compiles and its core logic passes the automated tests.

| # | Feature | Status | Note |
|---|---|---|---|
| 1 | AI Color Correction Pro | Built, not device-tested | Curves, colour wheels, six hue bands, .cube LUT import and automatic colour from on-device scene analysis. |
| 2 | Smart HDR Enhancement | Partial, not device-tested | HDR videos are detected and processed at 10 bits, but iOS hands them to apps as SDR, and the glasses show SDR. |
| 3 | AI 4K Upscaling | Built, not device-tested | Apple's VideoToolbox super resolution: live for small videos, best model in the processing queue. Needs a recent iPhone. |
| 4 | Ultra Sharp AI | Built, not device-tested | GPU sharpening that limits halos, texture boost and extra detail on detected faces. |
| 5 | AI Noise Reduction | Built, not device-tested | VideoToolbox temporal noise filter plus spatial and colour-noise cleanup on the GPU. |
| 6 | AI Video Restoration | Built, not device-tested | Block, banding and scratch cleanup, temporal noise and upscaling, live or as a saved copy. No colourising. |
| 7 | Motion AI 120Hz | Built, not device-tested | VideoToolbox frame interpolation doubles the frame rate where the iPhone supports it. |
| 8 | OLED Black Optimizer | Built, not device-tested | Black level, shadows, gamma and highlight protection. |
| 9 | Cinema Infinity | Built, not device-tested | Screen size, distance, height and curve in a virtual room, plus a flat mode. |
| 10 | Infinite Multi-Screen | Built, not device-tested | Several web, PDF, notes and video panels on the glasses. iOS gives one external screen, so the panels share it. |
| 11 | AI 2D-to-3D Pro | Built, not device-tested | Depth Anything V2 on the Neural Engine makes side-by-side 3D. Switch the glasses to 3D mode; the phone shows red/cyan. |
| 12 | VR Cinema 360 | Built, not device-tested | 360 and 180 videos and 3D side-by-side/top-bottom. Look around with a finger, AirPods or the iPhone. |
| 13 | Scene Intelligence | Built, not device-tested | On-device analysis of brightness, colour, motion, faces and scene type. |
| 14 | AI Auto Director | Built, not device-tested | Adjusts exposure, colour and detail per scene, smoothly. |
| 15 | Cinematic Profiles | Built, not device-tested | Cinema, film and style presets, your own presets, LUTs and picture settings export/import. |
| 16 | Gaming Vision | Built, not device-tested | Lowest-delay processing and brighter shadows for content shown by this app. |
| 17 | UltraWide Cinema | Built, not device-tested | 16:9, 21:9 and 32:9 framing on a flat or curved screen. |
| 18 | Eye Comfort AI | Built, not device-tested | Warm and night presets and break reminders. |
| 19 | Smart Head Tracking | Partial, not device-tested | VITURE gives no iOS access to the glasses' sensors. AirPods or iPhone motion are used instead; the glasses' own 3DoF still works. |
| 20 | AI Live Subtitles | Built, not device-tested | Speech-to-text on the iPhone, then on-device translation. Languages depend on what iOS has downloaded. |
| 21 | Spatial Audio Engine | Built, not device-tested | Equaliser, dialogue boost, night mode and iOS head-tracked spatial audio on supported AirPods. |
| 22 | Compression Fix AI | Built, not device-tested | Removes blocks and banding from compressed video on the GPU. |
| 23 | XR Display Calibration | Built, not device-tested | Test patterns, colour fringe and edge alignment, display report. |
| 24 | Live A/B Comparison | Built, not device-tested | Split screen and hold for the original. |
| 25 | Cloud AI Super Engine | Built, not device-tested | Runs on the iPhone instead of a server: the processing queue saves upscaled, smoothed, cleaned and steadied copies. |
| 26 | AI Personal Presets | Partial, not device-tested | Your presets, and each video remembers its own settings and screen. It does not learn your taste. |
| 27 | Smart Gesture Controller | Built, not device-tested | Hand gestures through the front camera, game controllers, keyboards and AirPods buttons. |
| 28 | AI Movie Experience | Built, not device-tested | Automatic picture, room lighting, subtitles, film companion and voice commands together. |
| 29 | Nebula Streaming Hub | Built, not device-tested | Browser, tabs, bookmarks, history, workspaces and glasses screen. Netflix, Disney+ and Prime open best in their own apps; their picture cannot be processed. |
| 30 | AI Cinema Director | Built, not device-tested | Scene-aware picture and room lighting that follow the film. |
| 31 | Virtual IMAX Theater | Built, not device-tested | A large curved screen in a lit virtual room. |
| 32 | AI Ambient Cinema | Built, not device-tested | Room light and glow follow the video's colours, with optional ambient sound. |
| 33 | AI Movie Companion | Built, not device-tested | Film facts from Wikipedia on request; recaps and answers from the subtitles need Apple Intelligence. |
| 34 | AI Voice Dubbing | Partial, not device-tested | Reads translated subtitles with iOS voices. It cannot copy the actors' voices. |
| 35 | Optical Vision Correction | Partial, not device-tested | Colour fringe, edge distortion and scale alignment. Eyesight correction needs lenses. |
| 36 | AI Local Contrast Pro | Built, not device-tested | Local contrast and shadow lift on the GPU. |
| 37 | AI Face Detail Recovery | Built, not device-tested | Vision finds faces and the GPU adds detail only there. |
| 38 | Film Look Generator | Built, not device-tested | Film grain, vignette and film presets. |
| 39 | AI Video Stabilizer | Built, not device-tested | Live stabilising with Vision, and a smoother two-pass version in the processing queue. |
| 40 | Gaming Arena 360 | Partial, not device-tested | Cloud gaming sites on the big screen or in the virtual room. Games are not rendered in 360. |
| 41 | AI Gaming Optimizer | Partial, not device-tested | Advice from what iOS reports. It cannot change other apps or the glasses' settings. |
| 42 | Spatial Gaming HUD | Built, not device-tested | Clock, battery, network, frame rate and heat overlay on the glasses. |
| 43 | Virtual Workspace 360 | Partial, not device-tested | Templates of web, PDF and notes panels on the glasses. Panels are flat, not placed around you. |
| 44 | Nebula AI Assistant | Built, not device-tested | Arabic and English voice or text commands work offline; open questions need Apple Intelligence. |
| 45 | Universal Live Translator | Built, not device-tested | Listens and translates on the iPhone, and can speak the translation. |
| 46 | AI Visual Memory | Built, not device-tested | Saved moments and notes with search by words and day. |
| 47 | GPU Auto Scaling | Built, not device-tested | On the iPhone instead of servers: work is lowered automatically by heat, battery and memory. |
| 48 | Social Cinema Universe | Partial, not device-tested | SharePlay over FaceTime with chat. Everyone needs the same video file. |
| 49 | AI Dream Environments | Built, not device-tested | Built-in rooms, rooms from a description, and Image Playground backdrops. |
