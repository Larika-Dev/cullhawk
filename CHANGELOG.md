# Changelog

Every version of Cullhawk, newest first.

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
