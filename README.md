# Cullhawk

Photo culling for photographers. A wedding or event shoot produces 3,000–5,000
frames. Cullhawk scores each one, groups near-duplicates into moments, ranks
every moment best-first, says why each frame got its decision, and hands the
result to Lightroom. Everything runs on the Mac, so there's no cap on shoots or
photos.

**Cullhawk is free**, for personal and commercial use, including paid client work.
Only Larika-Dev distributes it. See [License](#license).

## The Mac app

![Welcome screen](docs/screenshots/welcome.png)

```sh
scripts/build-app.sh --open     # builds .build/app/Cullhawk.app
```

Drop a shoot folder on the window (or the Dock icon). Cullhawk analyses it with a
live progress view, then shows every **moment** with its frames ranked best-first.
Analyses are cached, so reopening a shoot is instant. Your own decisions are kept
per shoot and survive relaunching.

| Key | Action |
| --- | --- |
| P / U / X | Mark as pick / alternate / reject (then move to the next photo) |
| R | Go back to Cullhawk's suggestion |
| ← → | Previous / next photo |
| ↑ ↓ | Previous / next moment |
| Space | Open or close the loupe |
| Z | Zoom the loupe to the faces, to compare eyes across a burst |
| F | Show face boxes with eye and focus readings |
| ⌘1 / ⌘2 | Moments / grid |
| ⌘E | Export ratings and labels to Lightroom |
| ⇧⌘E | Copy picks to a folder |
| ⌘Z | Undo any decision |

The sidebar filters by decision or by reason ("eyes closed", "motion blur"…). The
inspector shows the reason, the score breakdown, each face close up, and the raw
measurements. Strictness for focus, eyes, exposure and grouping is adjustable in
Settings (⌘,) and re-culls instantly, with no re-analysis.

![Export to Lightroom](docs/screenshots/export.png)

### Releasing

`scripts/release.sh` signs the app with a Developer ID, notarizes it with Apple,
staples the ticket and writes `.build/app/Cullhawk-<version>.zip` for download.
It needs an Apple Developer Program membership; the one-time setup is at the top
of the script.

## Checks

**Rejects** make a frame unusable, and it is never picked:

| Check | How |
| --- | --- |
| Blurry | Laplacian variance over the sharpest tiles of the frame, with sensor noise subtracted, so grain doesn't pass for detail and a sharp subject on a soft background still passes |
| Motion blur | A soft frame whose remaining edges all run one way (structure-tensor coherence): camera shake or panning rather than missed focus |
| Soft focus on face | Sharpness around the eyes (Vision eye landmarks) for every main face; one sharp face is enough for a couple shot |
| Eyes closed | Eye openness from the eye contour; one blink rejects a group shot |
| Over/underexposed | Mean luminance and the share of clipped highlights and crushed shadows |

**Warnings** lower the score, but the frame can still be picked:

| Check | How |
| --- | --- |
| Slightly soft | Sharp enough to keep, not crisp |
| Subject out of focus | No faces, and the main subject found by Vision saliency is soft while something else is sharp |
| Eyes half closed | Between open and closed, or eyes that look closed while the head is tilted down (looking at a bouquet isn't a blink) |
| Face too dark / blown out | Exposure inside each face. The darkness threshold is kept low so that darker skin is never mistaken for underexposure |
| Face cut off | A main face runs into the frame edge |
| Clipped highlights, low contrast | From the luminance histogram |
| Noisy | Sensor noise estimated from the flattest parts of the frame (Immerkær's method) |
| Tilted horizon | Vision horizon detection; tilts past 10° are taken as deliberate |
| Utility shot | Apple's aesthetics model says it's a document, receipt or screenshot (macOS 15+) |

Faces shorter than 6% of the frame count as background and are ignored. With the
head turned towards profile, only the nearer eye counts.

## Scoring, ranking and reasons

Each frame gets a 0–100 score from focus, eyes, exposure, Vision's face capture
quality, Apple's aesthetics score (macOS 15+) and composition. Each warning takes
a few points off. Near-duplicates are grouped by Vision image feature prints and
capture time. Within each moment, frames are ranked best-first. When frames score
within `tieMargin` points of the best, the one with the best face quality goes
first, since near-identical frames should be decided by the faces.

Every frame gets a reason, for example:

```
moment 12 (5 frames)
   88.1  IMG_4021.CR3      pick: best of 5 (score 88), over IMG_4020.CR3 for better faces
   88.9  IMG_4020.CR3      alternate: #2 of 5, faces not as good as IMG_4021.CR3
   81.0  IMG_4019.CR3      alternate: #3 of 5, 7.1 below IMG_4021.CR3; tilted horizon
   62.4  IMG_4022.CR3      rejected: eyes closed
   40.2  IMG_4018.CR3      rejected: motion blur
```

## Usage

```sh
swift build -c release
.build/release/cullhawk ~/Shoots/2026-12-05-wedding -v --write-xmp --face-panels panels --report cull.json
```

- `-v` lists every moment, best frame first, with reasons.
- `--face-panels <dir>` saves one image per moment with every face cropped side by
  side: one row per frame (best first), one column per person, and a coloured stripe
  for the decision.
- `--report <file>` saves every measurement, score breakdown and reason as JSON.
- `--settings <file>` loads threshold overrides from a JSON object. Run
  `--print-settings` to see them all. Unknown keys are an error, so a typo can't
  silently do nothing.

### Lightroom

| Decision | Lightroom |
| --- | --- |
| pick | 3–5 stars by score, green label |
| alternate | 1 star |
| reject | 0 stars, red label |

Lightroom's pick/reject flags live only in its catalog, so ratings and labels are
how a cull gets handed over. RAW files get an `.xmp` sidecar. Existing sidecars are
merged, never replaced, and one that can't be parsed is left alone. JPEG, HEIC,
TIFF, PNG and DNG keep XMP inside the file, so they're only written with
`--embed`. This rewrites the file's metadata without re-encoding the pixels. If the
photos are already in a catalog, run *Metadata › Read Metadata from Files* in
Lightroom.

When a RAW and a JPEG share a name, only the RAW is analysed.

The defaults are starting points and still need calibrating against real shoots.

## Development

Requires macOS 14+ and Swift 6. Command Line Tools are enough; Xcode isn't needed.

```sh
swift build
scripts/test.sh
```

`CullhawkCore` holds all the analysis, scoring, grouping, ranking and face-panel
logic. `cullhawk` (the command line) and `CullhawkApp` (the SwiftUI Mac app) are
thin layers over it.

Debug builds of the app can be driven by a script that snapshots its windows,
for reviewing the UI without screen-recording permission. See
`Sources/CullhawkApp/DebugDriver.swift`.

## License

Cullhawk is freeware under the [Cullhawk Freeware License](LICENSE):

- **Free to use** for personal and commercial work, on any number of Macs, with
  no fees or per-photo charges.
- **Only Larika-Dev distributes it.** Please don't share copies, mirror it or
  publish modified versions. Link to the official download instead.
- You may read the source and build it for your own use.
- Your photos, and the ratings and reports Cullhawk makes from them, are yours.

Because redistribution is restricted, Cullhawk is source-available, not open
source.

## Dependencies

Cullhawk has no third-party dependencies. It uses only the Swift standard library
and Apple system frameworks that ship with macOS (ImageIO, CoreGraphics, Vision).
It bundles no machine-learning models, datasets, fonts or other third-party assets.
