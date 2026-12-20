# The Tidekeep workspace

Tidekeep 0.3 takes its palette and silhouettes from an illustrated shoreline. A violet wave frames the storage reading. The wave curls left when a folder opens, leaving the sky and palm trees in place above the work area. The five tabs share one scan, one selection and one review bar.

[Watch the sample tour](Tidekeep.mp4) · [Try the walkthrough](UsingTidekeep.md)

![Moonlit workspace with color-coded folder rows](Images/night.png)

## Research behind the layout

| Reference | What we used in Tidekeep |
| --- | --- |
| Apple’s [materials guidance](https://developer.apple.com/design/human-interface-guidelines/materials) | Keep moving contours away from the data. A warm, nearly opaque panel separates the file list from the animated water. Thin separators and type carry the hierarchy. Increase Contrast or Reduce Transparency switches the work surface to a solid color. |
| Apple’s [motion guidance](https://developer.apple.com/design/human-interface-guidelines/motion) | Movement explains where a folder opened, where a preview came from and which values changed. The wave moves aside to make room. Switching tools keeps the window still. Reduce Motion removes the large movements and the water loop. |
| [DaisyDisk](https://daisydiskapp.com/) and a [walkthrough of its disk map](https://macborn.com/posts/daisydisk-where-did-all-my-mac-storage-go) | Pair the visual overview with readable paths and byte counts. Map offers a ring and a treemap. Both use the same accessible list and folder trail. |
| CleanMyMac’s [Space Lens browsing behavior](https://macpaw.com/support/cleanmymac/knowledgebase/space-lens-results) | Connect pointer exploration, precise entries and navigation history. Quick Open also drives the same size readout from the keyboard. Highlighting a result leaves the review untouched. |

These were desk research and interface comparisons. We have not conducted a usability study. The coastal scene is redrawn in code from the visual reference. The Dock icon uses a separate generated illustration.

## What stays put

- **Open a folder.** The disk reading gives way to the measured folder size. The available disk reading stays underneath the folder size. Choosing a folder on Overview opens the matching Map level.
- **Explore.** Views visited during the current scan retain their scroll state, map trail, filter choices and target. Their offscreen controls are hidden from hit testing and accessibility. The search in one tool never rewrites the search in another.
- **Inspect.** A pointer preview is temporary. In Quick Open, the arrow keys preview a result. Escape from a cache inspection restores the previous query and keyboard position. The pinned and unpinned Orbit checkouts make a useful test.
- **Choose.** A solid line in Plan shows the existing selection. Dashes show additional suggestions. A dot marks the goal. Only explicit selections reach Review.
- **Confirm.** Approval opens its own system sheet for a deliberate stop before the app can request any Trash moves. Closing a scan clears its temporary state. The safety rules and limitations are covered in [Review and recovery](Execution.md).

![An illustrated island and folder mark an empty selection](Images/empty.png)

## Light, water and motion

[CoastArt](../Sources/Tidekeep/CoastArt.swift) draws the beach, birds, palms, sky and rolling water with Bézier curves. The crest rises and rolls, the fronds bend about the crown and the gulls beat their wings. Light and Dark use the same geometry. A 24-second cycle keeps the start and end continuous.

The [live compositor](../Sources/Tidekeep/CoastCompositor.swift) samples paths off the main thread, then gives them to [Core Animation](https://developer.apple.com/documentation/quartzcore/cashapelayer/path) for interpolation. SwiftUI positions the scene when a folder opens or closes. The app needs no video files, remote images or continuous application timer for idle motion.

Tidekeep suspends ambient motion when inactive, covered, in Low Power Mode or when Reduce Motion is on. Settings also offers a still version. The [scene tests](../Tests/TidekeepTests/CoastArtTests.swift) check for matching curve commands, smooth loop boundaries in both appearances, round sun and moon shapes, and correct suspension and resumption.

The [sample movie renderer](../Sources/Tidekeep/TourCapture.swift) composes the SwiftUI layers over the same animated paths. It renders at 1536 × 1024 and 60 frames per second. Its data comes from the isolated sample workspace. Its timing does not measure live scan or display performance.

![The appearance chooser shows each environment before switching](Images/preferences.png)

## Reproduce the visual checks

Run these from the repository root on a Mac with the [build tools](Packaging.md) installed.

```sh
Scripts/gallery.sh
Scripts/gallery.sh --panels
Scripts/gallery.sh --compact
Scripts/gallery.sh --compact --panels
Scripts/gallery.sh --wide --quick
Scripts/gallery.sh --tall --quick
Scripts/gallery.sh --installer
Scripts/tour.sh
python3 Scripts/CheckMotion.py --tour .build/gallery-images/Tidekeep.mp4
```

The gallery writes to `.build/gallery-images/`. The different window sizes reuse filenames, so keep any images you want before rendering another size. The optional movie renderer needs FFmpeg with libx264. The check uses FFprobe and FFmpeg to decode the complete film, check the day and night scenes, and detect stalled animation. It never records a screen or audio.

For a keyboard check, try the sample and press ⌘K. Type Orbit, then use Down and Return to inspect the protected copy. Escape should return to the second result. Down and Return should open the PDF in Files. Visit Plan and Settings, then return to Files. The PDF filter should still be present.
