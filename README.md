# Cullhawk

Cullhawk culls photo shoots on the Mac. A wedding or event can easily run to 4,000 frames, most of them near-copies of each other. Cullhawk looks at every frame, works out which ones belong to the same moment, puts the best of each moment first and tells you in plain words why it picked or rejected each one. Then it hands the result to Lightroom.

It's free, for personal and commercial work alike, and everything runs on your Mac. Nothing is uploaded and there's no limit on shoots or photos.

![Welcome screen](docs/screenshots/welcome.png)

To build the app you only need Apple's Command Line Tools:

```sh
scripts/build-app.sh --open
```

That leaves Cullhawk.app in .build/app. Drop a shoot folder on the window or on the Dock icon. Analysis runs once, and the results are cached, so opening the same shoot again is instant. Your own picks and rejects are saved per shoot and survive relaunching.

What it checks for. A frame is rejected if it's blurry, if motion blur from camera shake smeared it, if focus missed every face (judged around the eyes, since that's where it matters), if someone's eyes are closed, or if it's badly over or under exposed. Smaller problems only lower the score: slightly soft focus, half closed eyes, a face that's too dark or blown out, a face cut off by the edge of the frame, clipped highlights, flat contrast, noise, a tilted horizon, or a shot that looks like a document or a receipt. Closed eyes are judged by comparing each person with themselves, never with a fixed idea of what open eyes look like, because eye shape varies so much from person to person. A blink is someone's eyes being much less open than in their own other frames of the same moment. When there's only one frame of someone, their eyes only count as closed if the outline is nearly flat and Core Image's separate blink detector agrees, so narrow or smiling eyes are never marked as closed and never lower the score. People looking down at a bouquet aren't mistaken for blinking, and in profile only the nearer eye counts. The darkness check on faces is set low on purpose so darker skin is never flagged as underexposed.

Smiles count too, spotted by Apple's Core Image face detector. When two frames of a moment score within a couple of points of each other, the one with the better faces goes first, judged on Vision's face quality score, then smiles, then eyes.

On macOS 15 and later Cullhawk also uses Apple's aesthetics model, which rates how good a photo looks beyond the technical checks. It feeds into the score, and the frames it likes best show up under Standouts in the sidebar.

Framing suggestions. When Vision finds a tilted horizon (between 1.5° and 10°, since steeper tilts are usually deliberate) Cullhawk works out the turn that levels it and the largest crop that leaves no blank corners. When the subject is small in the frame it also suggests a tighter crop around them, keeping the original aspect ratio. Press C in the loupe to see the suggestion. When you export to Lightroom you can choose to include it as an ordinary straighten and crop, which you can adjust or reset there. Photos you've already cropped are never touched, a crop Cullhawk suggested earlier is updated or taken back on the next export, and photos the camera stored sideways (most portrait frames) are left uncropped for now.

Using the app is mostly keyboard work.

| Key | What it does |
| --- | --- |
| P, U, X | Mark as pick, alternate or reject, then move on |
| R | Go back to Cullhawk's suggestion |
| ← → | Previous or next photo |
| ↑ ↓ | Previous or next moment |
| Space | Open or close the loupe |
| Z | Zoom to the faces, handy for comparing eyes across a burst |
| F | Show what was measured on each face |
| C | Show the suggested straighten and crop |
| ⌘1, ⌘2 | Moments or grid |
| ⌘E | Export ratings to Lightroom |
| ⌥⌘E | Save sneak peek JPEGs of the picks |
| ⇧⌘E | Copy the picks to a folder |
| ⌘Z | Undo |

The sidebar filters by decision or by reason, so you can look at every "eyes closed" reject in one go. The inspector on the right shows the reason, the score broken down, a close-up of each face and the raw measurements. Settings has sliders for how strict focus, eyes, exposure and grouping should be, and changing them re-sorts the shoot straight away without analysing anything again.

Lightroom doesn't store its pick and reject flags in files, so Cullhawk uses stars and colour labels instead. Picks get three to five stars depending on score and a green label, alternates get one star, and rejects get no stars and a red label. RAW files get an .xmp sidecar, merged into any sidecar that's already there and never replacing it. JPEG, HEIC, TIFF and DNG files carry their metadata inside, so Cullhawk only writes to them if you ask it to, and even then it only rewrites the metadata, not the pixels. If the photos are already in a Lightroom catalog, select them and choose Metadata › Read Metadata from Files.

![Export to Lightroom](docs/screenshots/export.png)

Sneak peeks are JPEGs of the picks for sharing the same night, 2048 or 3000 pixels on the long side or full size. They're straight out of camera rather than edits, saved in sRGB, and the location (GPS and IPTC place names) is left out unless you keep it. Camera and lens serial numbers and the owner's name are always removed, while artist and copyright stay so you keep the credit. Sneak peeks and copied picks have to go outside the shoot folder, so they're never mistaken for photos next time.

There's a command line version too, which does everything except the browsing:

```sh
swift build -c release
.build/release/cullhawk ~/Shoots/wedding -v --write-xmp --frame --sneak-peeks ~/Desktop/peeks
```

Run it with --help for the full list of options, including --report for a JSON file of every measurement and --settings for a file of tuned thresholds. The defaults are a starting point and are best adjusted against a shoot you've already culled by hand.

When Cullhawk opens it asks GitHub, at most once a day, whether a newer release is out, and if there is one it offers a link to it. It sends nothing about you or your photos, and you can turn it off in Settings or check by hand from the Cullhawk menu.

For development, scripts/test.sh runs the tests and scripts/release.sh signs, notarizes and packages a release, which needs an Apple Developer ID. The analysis lives in the CullhawkCore library, with the app and the command line tool as thin layers on top. What changed in each version is in [CHANGELOG.md](CHANGELOG.md). Cullhawk has no third party dependencies. It's built entirely on Swift and on frameworks that ship with macOS (Vision, Core Image, ImageIO and SwiftUI), and it bundles no outside models, fonts or artwork.

Cullhawk is freeware under the [Cullhawk Freeware License](LICENSE). You can use it for free, commercially or not, on as many Macs as you like, and you can read the source and build it for yourself. Please don't share copies, mirror it or publish modified versions: link people to the official download instead. Because of that, it's source available rather than open source. Your photos, and the ratings and reports Cullhawk makes from them, are yours.
