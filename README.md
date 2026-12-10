# Cullhawk

Cullhawk culls photo shoots on the Mac. A wedding or event can easily run to 4,000 frames, most of them near-copies of each other. Cullhawk looks at every frame, works out which ones belong to the same moment, puts the best of each moment first and tells you in plain words why it picked or rejected each one. Then it hands the result to Lightroom, Capture One, Photo Mechanic or Bridge.

It's free, for personal and commercial work alike, and everything runs on your Mac. Nothing is uploaded and there's no limit on shoots or photos. The current version is Beta 0.1 "Dawn".

![Welcome screen](docs/screenshots/welcome.png)

How it compares. Prices are the published prices in December 2026, billed yearly unless noted, and the features are those each company lists for its own plans. A dash means we couldn't confirm it from their plan listings, not that it's missing, so check their sites for current details.

| | Cullhawk | Aftershoot | Narrative | FilterPixel |
| --- | --- | --- | --- | --- |
| Price | Free | Select $10 a month ($15 monthly), all modules $45 a month | $10 to $60 a month ($15 to $79 monthly) | $14.99 to $64.99 a month |
| Shoot or photo limits | None | None | None | 20 to 140 smart culls a year, then $7.99 a shoot |
| Runs entirely on your Mac | Yes | Yes | Yes | No, culls in the cloud |
| Automatic first pass that picks keepers | Yes | Yes | Yes | Yes |
| Groups duplicates, finds blur and closed eyes | Yes | Yes | Yes | Yes |
| Eye and focus check on every face | Yes | — | Standard plan and up | — |
| Groups scenes and ranks them best first | Yes | — | Standard plan and up | — |
| Filter by score or focus | Yes | — | Standard plan and up | — |
| A score and a written reason for every photo | Yes | — | — | Yes |
| Finds key people and filters by person | Yes | Yes | — | — |
| Culls down to a set number of photos | Yes | Yes | — | — |
| Modes for different kinds of shoot | Yes | — | — | Yes |
| Side-by-side compare | Yes | Yes | Yes | — |
| Close-ups of every face in a burst | Yes | — | Standard plan and up | — |
| Face-to-face compare across frames | Yes | — | Standard plan and up | — |
| Import from several cards with renaming | Yes | — | Lite plan and up | — |
| Ratings for Lightroom, Capture One, Photo Mechanic and Bridge | Yes | Yes | Lightroom | Lightroom |
| Same-night JPEG export | Yes | — | — | Pro plan and up |
| Auto exposure and white balance for Lightroom | Yes | Edit module | Lite plan and up | — |
| Straightening | Yes | Edit module | Premium plan and up | — |
| Smart and headshot crops | Yes | Edit module | — | — |
| Subject masks | As image files | Edit module | — | — |
| Editing styles | Five built in | Edit module and marketplace | Standard plan and up | — |

What Cullhawk can't do is learn your personal editing style from your past edits, as Aftershoot and Narrative's paid editing can. Its looks are fixed starting points.

Getting photos in. Drop a shoot folder on the window or on the Dock icon, or choose Import from Cards (⇧⌘I) to copy photos off one or more memory cards first. The importer finds mounted cards by their DCIM folder, copies everything into one shoot folder and numbers the photos in the order they were taken across every card, so two bodies shooting the same day interleave properly. You choose the names from a template using the capture date, time, a running number, the camera's own file name, the camera model and the card name. A RAW file and its JPEG keep matching names. Backup copies from a camera's second card slot are noticed and copied once. Nothing is ever overwritten, every copy is checked against the original's size, and when it's done Cullhawk starts culling the new folder.

Analysis runs once and is cached, so opening the same shoot again is instant. Your own picks and rejects are saved per shoot and survive relaunching.

What it checks for. A frame is rejected if it's blurry, if motion blur from camera shake smeared it, if focus missed every face (judged around the eyes, since that's where it matters), if someone's eyes are closed, or if it's badly over or under exposed. Smaller problems only lower the score: slightly soft focus, half closed eyes, a face that's too dark or blown out, a face cut off by the edge of the frame, clipped highlights, flat contrast, noise, a tilted horizon, or a shot that looks like a document or a receipt.

Closed eyes are judged by comparing each person with themselves, never with a fixed idea of what open eyes look like, because eye shape varies so much from person to person. A blink is someone's eyes being much less open than in their own other frames of the same moment. When there's only one frame of someone, their eyes only count as closed if the outline is nearly flat and Core Image's separate blink detector agrees, so narrow or smiling eyes are never marked as closed and never lower the score. People looking down at a bouquet aren't mistaken for blinking, and in profile only the nearer eye counts. The darkness check on faces is set low on purpose so darker skin is never flagged as underexposed, and the exposure fix described below looks only at the whole frame, never at faces.

Smiles count too, spotted by Apple's Core Image face detector. When two frames of a moment score within a couple of points of each other, the one with the better faces goes first, judged on Vision's face quality score, then smiles, then eyes. On macOS 15 and later Cullhawk also uses Apple's aesthetics model, which rates how good a photo looks beyond the technical checks. It feeds into the score, and the frames it likes best show up under Standouts in the sidebar.

Every photo gets a score out of 100 and a sentence on why it was picked, kept as an alternate or rejected, such as "alternate: #2 of 5, 3.4 below IMG_2210.CR3; slightly soft". The inspector breaks the score down into focus, eyes, exposure, face quality, smiles, aesthetics and composition.

Shoot types. Weddings, portraits, events, sports, landscapes and general shoots each value different things, so the shoot type menu in the toolbar changes how much each check counts and a few thresholds. Wedding mode leans on faces and moments. Portrait mode is strict about eyes and focus. Event mode groups moments more loosely for crowds and speeches. Sports mode cares most about sharp action and splits fast bursts finely. Landscape mode looks at light, aesthetics and a level horizon and hardly counts faces.

Culling to a number. By default Cullhawk picks the best frame of every moment, or more if you ask for several picks per moment. You can instead tell it to cull the whole shoot down to a set number, say 600 photos for a wedding gallery. It takes the best frame of the strongest moments first, then second best frames, and so on, so a short list still covers the whole day. Frames left out still say so in their reason.

People. Cullhawk finds the people who turn up across the shoot and lists them in the sidebar with their face and how many photos they're in, most often seen first, which usually puts the couple at the top. Click someone to see every frame they're in, for instance to check the bride has a good frame of every key moment. Within a burst people are followed by where they are in the frame. Across moments they're matched by how alike their faces look, using Apple's image fingerprints, and two faces in one photo are always two people. A slider in Settings decides how alike faces must be. It groups people by appearance only, never identifies anyone by name and nothing leaves your Mac.

Filtering. The sidebar filters by decision, by reason (every "eyes closed" reject in one go, say) and by person. The filter button in the toolbar adds a minimum score and a minimum focus on top, and holds the cull to a set number.

Comparing. Press K to put the best frames of a moment side by side, up to four at once, with zoom and panning kept in step across all of them. Z zooms each frame to its own faces. Press ⇧K to compare faces instead: one row per person and one column per frame, best frame first, with each face marked for eyes, focus and smiles, so the frame where everyone looks good stands out. In the loupe, F shows what was measured on each face, and the inspector shows a close-up of every face in the selected photo.

Framing. When Vision finds a tilted horizon (between 1.5° and 10°, since steeper tilts are usually deliberate) Cullhawk works out the turn that levels it and the largest crop that leaves no blank corners. When the subject is small in the frame it suggests a tighter crop around them, keeping the original aspect ratio, and when there's one clear person it also works out a 4:5 headshot crop with their eyes a third of the way down. Press C in the loupe to see the suggestion.

Handing off. Lightroom doesn't store its pick and reject flags in files, so Cullhawk uses stars and colour labels instead, which every major app reads. Picks get three to five stars depending on score and a green label, alternates get one star, and rejects get no stars and a red label. For Bridge, picks get its Approved label and rejects its own Reject rating. For Photo Mechanic, picks are also tagged. RAW files get an .xmp sidecar, merged into any sidecar that's already there and never replacing it. JPEG, HEIC, TIFF and DNG files carry their metadata inside, so Cullhawk only writes to them if you ask it to, and even then it only rewrites the metadata, not the pixels. If the photos are already in a Lightroom catalog, select them and choose Metadata › Read Metadata from Files.

![Export ratings](docs/screenshots/export.png)

The export can also carry starting edits for Lightroom and Camera Raw: the suggested straighten and crop or the headshot crop, an exposure fix that evens out brightness across the shoot with Lightroom's auto white balance, and one of Cullhawk's five styles (Clean, Warm Glow, Soft Film, Crisp and Classic Mono). These are ordinary settings you can adjust or reset in Lightroom. Cullhawk never writes over a crop or an edit you made yourself, and an edit it suggested earlier is updated or taken back on the next export. Photos the camera stored sideways (most portrait frames) are left uncropped for now. Install Cullhawk Styles in the File menu also saves the five styles as presets, so they appear in Lightroom Classic and Camera Raw under Cullhawk after a restart.

Sneak peeks are JPEGs of the picks for sharing the same night, 2048 or 3000 pixels on the long side or full size, optionally straightened and cropped. They're straight out of camera rather than edits, saved in sRGB, and the location (GPS and IPTC place names) is left out unless you keep it. Camera and lens serial numbers and the owner's name are always removed, while artist and copyright stay so you keep the credit.

Subject masks of the picks can be saved as greyscale PNGs, white where the subject is and black behind, either people with fine hair edges or the main subject whatever it is. They're for Photoshop, Affinity and similar apps. Lightroom can't load a mask from a file, so there it's quicker to use its own Select Subject. Copy Picks to Folder (⇧⌘E) copies the picks and their sidecars somewhere else. Exports have to go outside the shoot folder, so they're never mistaken for photos next time.

Using the app is mostly keyboard work.

| Key | What it does |
| --- | --- |
| P, U, X | Mark as pick, alternate or reject, then move on |
| R | Go back to Cullhawk's suggestion |
| ← → | Previous or next photo |
| ↑ ↓ | Previous or next moment |
| Space | Open or close the loupe |
| K | Compare the moment's best frames side by side |
| ⇧K | Compare every face across the moment |
| Z | Zoom to the faces |
| F | Show what was measured on each face |
| C | Show the suggested straighten and crop |
| ⌘1, ⌘2 | Moments or grid |
| ⇧⌘I | Import from cards |
| ⌘E | Export ratings |
| ⌥⌘E | Save sneak peek JPEGs of the picks |
| ⇧⌘E | Copy the picks to a folder |
| ⌘Z | Undo |

Settings has the shoot type, sliders for how strict focus, eyes, exposure and grouping should be, picks per moment and how closely faces must match. Changing any of them re-sorts the shoot straight away without analysing anything again.

There's a command line version too, which does everything except the browsing:

```sh
swift build -c release
.build/release/cullhawk ~/Shoots/wedding -v --shoot-type wedding --target 600 --write-xmp --tone --style clean
.build/release/cullhawk import /Volumes/CARD_A /Volumes/CARD_B --to ~/Shoots/wedding --name "smith_{date}_{seq}"
```

Run it with --help for the full list of options, including --people to list who appears across the shoot, --masks for subject masks, --sneak-peeks for JPEGs, --face-panels for close-ups of every face across each burst, --report for a JSON file of every measurement and --settings for a file of tuned thresholds. The defaults are a starting point and are best adjusted against a shoot you've already culled by hand.

To build the app yourself you only need Apple's Command Line Tools. scripts/build-app.sh --open builds it and leaves Cullhawk.app in .build/app, scripts/test.sh runs the tests, and scripts/release.sh signs, notarizes and packages a release, which needs an Apple Developer ID. The analysis lives in the CullhawkCore library, with the app and the command line tool as thin layers on top. Cullhawk has no third party code. It's built on Swift and on frameworks that ship with macOS, and it bundles no outside models or artwork. The one thing it bundles is its typeface, Roboto Condensed, which is free to use and share under the SIL Open Font License (Resources/Fonts/OFL.txt). What changed in each version is in [CHANGELOG.md](CHANGELOG.md).

When Cullhawk opens it asks GitHub, at most once a day, whether a newer release is out, and if there is one it offers a link to it. It sends nothing about you or your photos, and you can turn it off in Settings or check by hand from the Cullhawk menu.

Cullhawk is freeware under the [Cullhawk Freeware License](LICENSE). You can use it for free, commercially or not, on as many Macs as you like, and you can read the source and build it for yourself. Please don't share copies, mirror it or publish modified versions: link people to the official download instead. Because of that, it's source available rather than open source. Your photos, and the ratings and reports Cullhawk makes from them, are yours.
