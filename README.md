# Cullhawk

Photo culling for photographers. A wedding or event shoot produces 3,000–5,000
frames; Cullhawk scores each one, groups near-duplicates, picks the best of each
group and hands the result to Lightroom.

## What it checks

| Check | How |
| --- | --- |
| Blur | Variance of the Laplacian over the sharpest tiles of the frame, so a sharp subject on a soft background still passes |
| Missed focus on faces | The same measure inside each face found by Apple Vision |
| Closed eyes | Eye openness (height/width) from Vision's eye landmarks; one blink rejects a group shot |
| Exposure | Mean luminance and the share of clipped highlights and shadows |
| Near-duplicates | Vision image feature prints compared frame to frame, split on time gaps |

Faces shorter than 6% of the frame are treated as background and ignored.

## Usage

```sh
swift build -c release
.build/release/cullhawk ~/Shoots/2026-12-05-wedding --write-xmp --report cull.json
```

Every photo gets one of three decisions, written as XMP that Lightroom reads:

| Decision | Meaning | Lightroom |
| --- | --- | --- |
| pick | Best usable frame of its group | 3–5 stars by score, green label |
| alternate | Usable, but a better near-duplicate was picked | 1 star |
| reject | Blurry, missed focus, eyes closed or badly exposed | 0 stars, red label |

RAW files get an `.xmp` sidecar. Existing sidecars are merged, never replaced,
and one that can't be parsed is left alone. JPEG, HEIC, TIFF, PNG and DNG keep
XMP inside the file, so they're only written with `--embed`. This rewrites the
file's metadata without re-encoding the pixels. If the photos are already in a
catalog, run *Metadata › Read Metadata from Files* in Lightroom.

When a RAW and a JPEG share a name, only the RAW is analysed.

Run `cullhawk --help` for the thresholds you can tune. The defaults are starting
points and still need calibrating against real shoots.

## Development

Requires macOS 14+ and Swift 6. Command Line Tools are enough; Xcode isn't needed.

```sh
swift build
scripts/test.sh
```

## Dependencies and licensing

Cullhawk has no third-party dependencies. It uses only the Swift standard library
and Apple system frameworks that ship with macOS (ImageIO, CoreGraphics, Vision).
It bundles no machine-learning models, datasets, fonts or other third-party assets.
