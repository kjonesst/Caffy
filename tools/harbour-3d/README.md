# Harbour in 3D

Turns the harbour picture (`marketing/instagram-01/stills/1-outside.png`) into a 20 s film: the town, hills, water, app icon, sun and birds rise in 5 s, then the scene lives for 15 s. Houses, hills, trees and boats are solid shapes with the picture itself projected onto them, lit by a low sun.

    tools/harbour-3d/render.sh            the full film, about an hour on an M6
    tools/harbour-3d/render.sh preview    a small, quick version

It writes `harbour.mp4` (1080 × 1920, 60 fps, no sound) and `harbour.blend` to `marketing/instagram-01/harbour`. Run it again after a stop and it carries on from the last frame. After changing anything, empty `build/frames` first, or the old frames are kept.

It needs Blender 5.3 in Applications, and Caffy opened in Xcode once so its Lottie package is there.

## What to change where

- `pieces.py`: every piece's outline, distance and start time.
- `animate.py`: timing at the top (`WATER`, `SUNRISE`, `SURFACE`), then the movement of the water, boats, icon, sun, birds and camera.
- `scene.py`: shapes, materials, lights and the icon's size (`ICON`).
- `lottie/generate.py`: the rings, glints and splash. Blender can't play Lottie, so `lottie/export.swift` draws their frames with Caffy's Lottie package.
- `artwork.py`: cuts out the pieces and paints in what they hid. `build/art/check.png` shows the cuts.

## Notes

- The drawing only exists from one viewpoint, so the camera drifts gently. It never moves sideways by more than its move forward hides at the edges.
- Run one render at a time. Two at once are far slower than one.
- Keep `use_persistent_data` off. With it on, Blender dropped the whole scene on some frames.
- `harbour.blend` needs the `lottie-frames` folder beside it.
