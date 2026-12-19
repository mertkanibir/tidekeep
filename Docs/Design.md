# The Tidekeep workspace

Tidekeep 0.2 follows one folder from the first disk reading to the last review. The lens stays on screen. A single panel holds the current tool. The five tabs share one scan, one selection and one review bar.

[Watch the sample tour](Tidekeep.mp4) · [Try the walkthrough](UsingTidekeep.md)

![The sample workspace in the evening](Images/night.png)

## Research behind the layout

| Reference | What we used in Tidekeep |
| --- | --- |
| Apple’s [materials guidance](https://developer.apple.com/design/human-interface-guidelines/materials) | Keep fine detail behind a diffused surface. The panel picks up the color of its part of the scene. Thin separators and type carry the hierarchy. Increase Contrast or Reduce Transparency switches the work surface to a solid color. |
| Apple’s [motion guidance](https://developer.apple.com/design/human-interface-guidelines/motion) | Movement explains where a folder opened, where a preview came from and which values changed. The lens moves once to make room. Switching tools keeps the window still. Reduce Motion removes the large movements and the water loop. |
| [DaisyDisk](https://daisydiskapp.com/) and a [walkthrough of its disk map](https://macborn.com/posts/daisydisk-where-did-all-my-mac-storage-go) | Pair the visual overview with readable paths and byte counts. Map offers a ring and a treemap. Both use the same accessible list and folder trail. |
| CleanMyMac’s [Space Lens browsing behavior](https://macpaw.com/support/cleanmymac/knowledgebase/space-lens-results) | Connect pointer exploration, precise entries and navigation history. Quick Open also drives the same size readout from the keyboard. Highlighting a result leaves the review untouched. |

These were desk research and interface comparisons. We have not conducted a usability study. The artwork, layouts and controls are original to Tidekeep.

## What stays put

- **Open a folder.** The disk reading gives way to the measured folder size. The available disk reading stays below the lens. Choosing a folder on Overview opens the matching Map level.
- **Explore.** Views visited during the current scan retain their scroll state, map trail, filter choices and target. Their offscreen controls are hidden from hit testing and accessibility. The search in one tool never rewrites the search in another.
- **Inspect.** A pointer preview is temporary. In Quick Open, the arrow keys preview a result. Escape from a cache inspection restores the previous query and keyboard position. The pinned and unpinned Orbit checkouts make a useful test.
- **Choose.** A solid arc in Plan shows the existing selection. A dashed arc shows additional suggestions. The point marks the goal. Only explicit selections reach Review.
- **Confirm.** Approval opens its own system sheet for a deliberate stop before the app can request any Trash moves. Closing a scan clears its temporary state. The safety rules and limitations are covered in [Review and recovery](Execution.md).

## Light, water and motion

The day and night environments, glass lenses and app icon use original generated artwork. The water animation comes from a [local renderer](../Scripts/Water.cpp). It computes a periodic set of travelling wave normals and moving refracted light on a fixed environment. The two silent 12-second movies run at 24 frames per second. No video service or asset download is needed at runtime.

One muted player loops the active appearance. Tidekeep pauses playback when inactive, occluded or in Low Power Mode. The still image remains available with animation off. Foreground labels, counts, progress, buttons, chart marks and hit targets are live SwiftUI components.

The [sample movie renderer](../Sources/Tidekeep/TourCapture.swift) places the same SwiftUI layers over the shipped water loops and interpolates their positions. It uses only an isolated sample workspace. It is a composed walkthrough, so its timing does not measure live scan or redraw performance.

![The appearance chooser shows each environment before switching](Images/preferences.png)

## Reproduce the visual checks

Run these from the repository root on a Mac with the [build tools](Packaging.md) installed.

```sh
Scripts/gallery.sh
Scripts/gallery.sh --panels
Scripts/gallery.sh --compact
Scripts/gallery.sh --compact --panels
Scripts/gallery.sh --installer
Scripts/tour.sh
python3 Scripts/CheckMotion.py --tour .build/gallery-images/Tidekeep.mp4
```

The gallery writes to `.build/gallery-images/`. Compact mode reuses the filenames at the smallest supported window size. The optional movie renderer needs FFmpeg with libx264. The motion check uses FFprobe and FFmpeg to decode the complete movies, catch stalled frames and compare the loop join with ordinary adjacent frames. It never captures a screen or audio. Maintainers can regenerate the two bundled videos with `Scripts/water.sh`. A regular build uses the checked-in media.

For a keyboard check, try the sample and press ⌘K. Type Orbit, then use Down and Return to inspect the protected copy. Escape should return to the second result. Down and Return should open the PDF in Files. Visit Plan and Settings, then return to Files. The PDF filter should still be present.
