<p align="center"><img src="docs/logo.svg" width="128" alt="Cullhawk logo"></p>

<h1 align="center">Cullhawk</h1>

<p align="center">Free photo culling for the Mac. The best frame of every moment, with the reason why.</p>

<p align="center"><a href="https://github.com/Larika-Dev/cullhawk/releases/latest">Download</a> · <a href="CHANGELOG.md">What's new</a> · <a href="LICENSE">License</a></p>

![Welcome screen](docs/screenshots/welcome.png)

A wedding or event can easily run to 4,000 frames, most of them near-copies of each other. Cullhawk looks at every frame, groups the ones that belong to the same moment, puts the best of each moment first and tells you in plain words why it picked or rejected each one. Then it hands the result to Lightroom, Capture One, Photo Mechanic or Bridge.

It's free for personal and commercial work, there's no limit on shoots or photos, and everything runs on your Mac. Nothing is uploaded. The current version is Beta 0.1.3 "Dawn".

Getting started takes a minute.

1. Download Cullhawk from the [latest release](https://github.com/Larika-Dev/cullhawk/releases/latest), unzip it and drag Cullhawk into your Applications folder. It needs macOS 14 or later on an Apple silicon Mac.
2. Cullhawk isn't notarized by Apple yet, so the first time, macOS says it "is damaged" and offers to move it to the Trash. It isn't damaged. Click Cancel, open Terminal and run the line below, then open Cullhawk as usual.
3. Drop a folder of photos on the window, or choose Import from Cards to copy them off your memory cards first.

```sh
xattr -dr com.apple.quarantine /Applications/Cullhawk.app
```

A typical cull goes like this.

1. Pick the shoot type from the toolbar (wedding, portrait, event, sports, landscape or general) so Cullhawk knows what matters most.
2. Let it analyse. That happens once; reopening the same shoot later is instant.
3. Walk through the moments with the arrow keys. The best frame of each is already marked as a pick, with a sentence on why. Press P, U or X to change any call, and K to compare a moment's best frames side by side.
4. Press ⌘E to hand the ratings to your editing app, and ⌥⌘E if you want sneak peek JPEGs to share tonight.

Everything Cullhawk does, at a glance.

| | What it does |
| --- | --- |
| Import | Copies photos off one or more cards into one folder, renamed and numbered in the order they were taken across every card. RAW and JPEG pairs keep matching names, second-slot backups are copied once and nothing is overwritten. |
| Checks | Rejects blur, camera shake, missed focus on faces, closed eyes and bad exposure. Lowers the score for soft focus, half-closed eyes, faces too dark or blown out or cut off, clipped highlights, flat contrast, noise, tilted horizons and utility shots. |
| Moments | Groups near-identical frames and ranks each moment best first. When frames are nearly tied, better faces and smiles decide. |
| Reasons | Every photo gets a score out of 100 and a sentence, such as "alternate: #2 of 5, 3.4 below IMG_2210.CR3; slightly soft". |
| Shoot types | Six modes that weigh the checks differently, from faces and moments for weddings to sharp action for sports. |
| Cull to a number | Cuts the whole shoot to, say, 600 picks, best frames of the strongest moments first, so the whole day stays covered. |
| People | Lists everyone who appears across the shoot with their face. Click someone to see every frame they're in. |
| Filters | By pick, alternate or reject, by reason, by person, by minimum score or focus, and Standouts for the frames Apple's aesthetics model likes best. |
| Compare | Up to four frames side by side with zoom kept in step, or every face of a moment frame by frame. |
| Hand off | Stars and colour labels for Lightroom, Capture One, Photo Mechanic and Bridge, in .xmp sidecars or inside JPEG, HEIC and DNG files. |
| Starting edits | Optional straighten and crop, headshot crops, an exposure fix with auto white balance, and five built-in styles, as ordinary Lightroom settings you can change. |
| Sneak peeks | JPEGs of the picks at 2048 px, 3000 px or full size, with location and serial numbers removed. |
| Masks | Subject masks of the picks as PNG files for Photoshop or Affinity. |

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

The keys you'll use most.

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

Fair to every face. Closed eyes are judged by comparing each person with themselves, never with a fixed idea of what open eyes look like, because eye shape varies so much from person to person. A blink is someone's eyes being much less open than in their own other frames of the same moment. With only one frame of someone, their eyes only count as closed if the outline is nearly flat and Core Image's separate blink detector agrees, so narrow or smiling eyes are never marked as closed. People looking down at a bouquet aren't mistaken for blinking. Face quality works the same way: each person's frames are compared with their own best frame of the moment, never with anyone else's face. The darkness check on faces is set low on purpose so darker skin is never flagged as underexposed, and the exposure fix looks only at the whole frame, never at faces, and never darkens a bright scene that isn't blown out. People are grouped by appearance only and never identified by name.

How ratings reach your editing app. Lightroom doesn't store its pick and reject flags in files, so Cullhawk uses stars and colour labels, which every major app reads. Picks get three to five stars depending on score and a green label, alternates one star, and rejects no stars and a red label. Bridge gets its own Approved label and Reject rating, and in Photo Mechanic picks are also tagged. RAW files get an .xmp sidecar, merged into any that's already there. JPEG, HEIC, TIFF and DNG files keep their metadata inside, so Cullhawk only writes to them if you ask, and even then it never touches the pixels. If the photos are already in Lightroom, select them and choose Metadata › Read Metadata from Files.

![Export ratings](docs/screenshots/export.png)

Starting edits are optional and are ordinary Lightroom settings you can adjust or reset. Cullhawk never writes over a crop or an edit saved to the files, and an edit it suggested earlier is updated or taken back on the next export. Lightroom normally keeps your edits in its catalog, where Cullhawk can't see them, so if you've already edited some photos, choose Metadata › Save Metadata to Files in Lightroom before exporting. Install Cullhawk Styles in the File menu adds the five styles (Clean, Warm Glow, Soft Film, Crisp and Classic Mono) to Lightroom Classic and Camera Raw as presets.

Settings has the shoot type, sliders for how strict focus, eyes, exposure and grouping should be, picks per moment and how closely faces must match. Changes re-sort the shoot straight away without analysing anything again.

There's a command line version too, which does everything except the browsing:

```sh
swift build -c release
.build/release/cullhawk ~/Shoots/wedding -v --shoot-type wedding --target 600 --write-xmp --tone --style clean
.build/release/cullhawk import /Volumes/CARD_A /Volumes/CARD_B --to ~/Shoots/wedding --name "smith_{date}_{seq}"
```

Run it with --help for every option, including --people, --masks, --sneak-peeks, --face-panels, --report for a JSON file of every measurement and --settings for a file of tuned thresholds.

Building it yourself only needs Apple's Command Line Tools. scripts/build-app.sh --open builds Cullhawk.app into .build/app, scripts/test.sh runs the tests, and scripts/release.sh signs and notarizes a release, which needs an Apple Developer ID. The analysis lives in the CullhawkCore library, with the app and the command line tool as thin layers on top. Cullhawk has no third party code and is built on Swift and frameworks that ship with macOS. The one thing it bundles is its typeface, Roboto Condensed, under the SIL Open Font License (Resources/Fonts/OFL.txt).

Privacy. Your photos never leave your Mac. Once a day at most, Cullhawk asks GitHub whether a newer release is out and offers a link if there is. It sends nothing about you or your photos, and you can turn it off in Settings.

Cullhawk is freeware under the [Cullhawk Freeware License](LICENSE). You can use it for free, commercially or not, on as many Macs as you like, and you can read the source and build it yourself. Please don't share copies, mirror it or publish modified versions; link people to the official download instead. That makes it source available rather than open source. Your photos, and the ratings and reports Cullhawk makes from them, are yours.
