# Changelog

Every version of Cullhawk, newest first.

0.1.3 Beta “Dawn”, December 11, 2026

Fairer face scores.

Fairness
- The face part of the score now compares each person only with their own other frames of the moment. Before, Vision's rating of a face counted as it was, so someone Vision happens to rate lower scored a little lower everywhere. Now a person's best frame of a moment gets full marks, and someone photographed once is never marked down for how their face looks.

0.1.2 Beta “Dawn”, December 10, 2026

A calmer, steadier window.

Fixes
- Zooming in the loupe works like Preview: pinch or ⌘-scroll zooms where your fingers or pointer are, two-finger scrolling pans, and nothing wobbles or springs back. Double-click zooms in on the spot you clicked and back out again.
- Animations across the app settle without overshooting.
- Export, sneak peeks, masks and import open as full pages in the window instead of floating sheets on top of it.
- The sidebar and inspector are solid panels attached to the window instead of floating glass panes, with a toolbar button and ⌃⌘S to hide the sidebar.
- The score, focus and cull-to-a-number controls live at the foot of the sidebar instead of in a pop-up.
- Counts read "1 pick" rather than "1 picks".

0.1.1 Beta “Dawn”, December 10, 2026

A new look, plus security and bug fixes from a second review of everything new in 0.1.

Design
- A new logo: a hawk's head in white on black with an orange beak, used for the app icon and inside the app.
- The whole app is set in Roboto Condensed, bundled under the SIL Open Font License.
- A dark redesign in the logo's black, white and orange, with a new welcome screen, solid dark sheets and condensed uppercase headings.
- The README opens with the logo, a quick start and a walk through a typical cull, and has a table of everything Cullhawk does.

Security
- Importing from cards copies only real files. Before, a shortcut on a card named like a photo was copied as a shortcut, so the photo was lost once the card was wiped.
- Two different photos with the same name and size, such as from two bodies of the same model, are both imported. Only byte-for-byte copies from a second card slot are skipped.
- The export and command line now warn that Lightroom's Read Metadata from Files replaces edits kept only in its catalog, and say to save metadata to files first so Cullhawk can leave them alone.

Fixes
- The exposure fix no longer darkens bright scenes such as beaches, snow or white dresses when nothing is blown out, which would have darkened the people in them.
- A RAW written to one card and its JPEG to the other are imported as one shot with matching names.
- A second import into the same folder never takes a name already used by another kind of file.
- Stop in the import sheet stops the copy, and the count afterwards only includes files that were copied.
- The Import button stays off while the plan for a new folder or name is still being worked out.
- People who aren't in the busiest frame of a moment are still found, so filtering by person no longer misses frames.
- The person filter keeps following the same person after a setting changes.
- Turning on cull to a set number starts from the current number of picks instead of making every usable frame a pick.
- Zoom to Faces in Compare keeps faces near the edge of the frame in view.
- On the command line, --shoot-type no longer crashes with a settings file that narrows the tilt range, and the settings file now adjusts the shoot type instead of being overwritten by it.

0.1 Beta “Dawn”, December 9, 2026

The first beta. Cullhawk now covers the whole trip from memory card to editing app.

New
- Import from cards: copies photos off one or more cards into one shoot folder, renamed from a template and numbered in capture order across every card. RAW and JPEG pairs keep matching names, second-slot backups are copied once, nothing is overwritten and every copy is checked.
- People: everyone who appears across the shoot is listed in the sidebar with their face. Click someone to see every frame they're in.
- Cull to a set number: keeps the best frame of the strongest moments first, then second-best frames, so a short list still covers the whole day.
- Shoot types: wedding, portrait, event, sports, landscape and general, each weighing the checks differently.
- Filter by a minimum score or focus.
- Compare: the best frames of a moment side by side with zoom kept in step (K), or every face across the moment, frame by frame (⇧K).
- Ratings for Bridge and Photo Mechanic as well as Lightroom and Capture One.
- Exposure fix and auto white balance for Lightroom, based on the whole frame and never on skin.
- Headshot crops: a 4:5 crop on the main face where there's one clear person, for Lightroom and for sneak peeks.
- Five built-in styles (Clean, Warm Glow, Soft Film, Crisp, Classic Mono), written into the export or installed as Lightroom and Camera Raw presets.
- Subject masks of the picks as PNG files, for people or for any main subject.
- Smiles now show in the score breakdown, and the inspector lists the people in each photo.
- The command line tool gains import, --shoot-type, --target, --people, --for, --tone, --style, --headshot, --masks and --install-styles.

Changes
- Cullhawk never writes a tone or style over edits you made yourself, and updates or takes back the ones it suggested earlier.
- The analysis cache format changed, so shoots are analysed once more the first time they're opened.
- The README now lists every feature and compares Cullhawk with Aftershoot, Narrative and FilterPixel.

0.0.3 “Elevate”, December 9, 2026

Security and bug fixes from a review of the whole app.

Security
- The update card only opens a Cullhawk release page on GitHub. Before, a crafted release link could have opened another file, app or website, including through "../" in the address.
- A tampered analysis cache can no longer make exports write to files outside the shoot, and can no longer crash the app.
- Open in Default App only opens real photos, never a script or app disguised with a photo's name.
- Sneak peeks with location turned off also drop IPTC place names and contact address, not just GPS. Camera and lens serial numbers and the owner's name are always removed; artist and copyright stay.
- Exporting an image that claims enormous dimensions is refused instead of using gigabytes of memory.

Fixes
- Copy Picks keeps every photo when two share a name, and each keeps its own sidecar.
- Two RAW files with the same name, such as IMG_1.CR2 and IMG_1.NEF, no longer overwrite each other's rating.
- The Stop button on sneak peeks now stops the export.
- Next and Previous no longer jump back to the first photo when a filter hides the current one.
- Undo history no longer carries over from one shoot to the next.
- The BEST badge always marks the moment's top frame, even when a filter is on.
- Reasons are worded correctly when two frames tie on score.
- Suggested crops are updated or removed on later exports, and are left off photos the camera stored sideways.
- Embedding ratings into JPEGs no longer makes the next open analyse the whole shoot again.
- Sneak peeks and copied picks can't be saved inside the shoot folder, where they'd be counted as photos.
- Folders and broken links with photo names are no longer treated as photos.
- Bad settings files and odd command-line numbers give an error instead of crashing.

0.0.2 “Elevate”, December 9, 2026

- Closed eyes are judged by comparing each person with their own other frames, never with a fixed eye shape. The old check wrongly rejected people whose open eyes are naturally narrower, including many East Asian people, and anyone smiling.
- With only one photo of someone, eyes count as closed only when the outline is nearly flat and Core Image's blink detector agrees.
- Release notes explain how to open the app the first time.

0.0.1 “Elevate”, December 9, 2026

- First public build: moments ranked best first with a reason for every photo, focus, motion blur, eye, exposure and composition checks, smiles, aesthetics standouts, straighten and crop suggestions, Lightroom ratings and labels, sneak peek JPEGs, face panels and an update check.
