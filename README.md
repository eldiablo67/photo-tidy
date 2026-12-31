# PhotoTidy

An iPhone app that cleans your photo library **on the phone**. It finds exact duplicates, look-alike shots (bursts and copies), blurry photos, dark shots and screenshots. It shows how much space you can free, and you choose what to delete. Deleted photos move to "Recently Deleted", so you can bring them back for 30 days.

All checks run on the device. There is no server, no account, no AI key, and nothing is uploaded.

```
photo library ──► small grayscale copy (256 px)
                     ├─► dHash fingerprint (64 bits) ──► look-alike groups (same time, close hash)
                     ├─► Laplacian variance          ──► blurry list
                     ├─► average brightness          ──► dark list
                     └─► screenshot flag             ──► screenshot list
same-size photos ──► original file bytes ──► SHA-256 ──► exact duplicate groups
groups ──► keep the sharpest / largest ──► you tick the extras ──► Recently Deleted
```

## Features

- **Exact duplicates.** Only photos with the same pixel size can be byte-identical copies. For those, PhotoTidy reads the original file bytes and compares a SHA-256 hash. Equal hash = exact copy. Sizes for these use the real file size.
- **Look-alikes.** A 64-bit difference hash (dHash) is made from a 9×8 grid of block averages. Two photos join a group when they were taken within 15 minutes of each other and their hashes differ in at most 8 of 64 bits. Groups are transitive (union-find).
- **Keep the best copy.** In each duplicate or look-alike group the app keeps the sharpest photo (then the largest). Only the extra copies are ticked for delete. Keepers can never be ticked.
- **Blurry photos.** Variance of the Laplacian on the small grayscale copy. Higher = more edge detail. Photos below 80 are listed, worst first.
- **Dark shots.** Average brightness below 10% (0.10). Often pocket or night shots.
- **Screenshots.** Read from the photo library's screenshot flag. Listed so you can check them; not ticked by default.
- **Space estimate.** About 0.35 bytes per pixel for photos that were not hashed, and the real byte count for exact duplicates. The app says "about" everywhere.
- **Delete with a safety net.** Photos move to Recently Deleted for 30 days. The app asks first and shows the count and size.
- **Share report.** A plain text summary (counts, estimated space, deleted photos) from the share button.
- **Scan again.** A fresh scan starts from the current library.

The scan rules live in one place: `PhotoTidy/Models/ScanModels.swift` (`ScanRules`).

## How this is different from ChatGPT

A chat model cannot read your photo library, cannot compare thousands of photos against each other, and cannot hold your files private. It also cannot give the same measured answer twice.

**Where PhotoTidy wins**

- **It reads the real library on the phone.** No upload, no account, no key.
- **Exact duplicates are proven.** A SHA-256 hash of the file bytes, not a guess.
- **Look-alikes use a measured fingerprint.** Same 64-bit hash, a fixed distance, a fixed time window. The same library gives the same groups every run.
- **The delete is reversible.** Recently Deleted keeps the photos for 30 days.
- **It explains its numbers.** Every rule is a constant you can read and change in `ScanRules`.

**Where a chat model wins**

- It can *describe* a photo in words ("a red car at night"). PhotoTidy does not understand what is in the photo; it only measures pixels.

**One-line pitch:** "I built a native iOS app in SwiftUI and PhotoKit that scans the photo library on the device with a SHA-256 hash, a dHash fingerprint, Laplacian sharpness and brightness, groups the results with union-find, and moves the chosen photos to Recently Deleted, with unit tests on the pure logic."

## Run it on your Mac and iPhone

You need a Mac with Xcode 15 or newer and an iPhone with iOS 16 or newer. A free Apple ID is enough.

1. Unzip or clone this repo on the Mac.
2. Double-click `PhotoTidy.xcodeproj`. Xcode opens the project.
3. In Xcode, click the **PhotoTidy** target (left sidebar) > **Signing & Capabilities**.
   - Tick **Automatically manage signing**.
   - Pick your **Team** (your Apple ID; add it in Xcode > Settings > Accounts if it is not listed).
   - If Xcode says the bundle ID is taken, change `com.prethyud.phototidy` to something like `com.yourname.phototidy`.
4. Connect the iPhone with a cable. Unlock it and tap **Trust**.
5. At the top of Xcode, pick your iPhone as the run destination, then press **Run** (the triangle).
6. The first time, the iPhone asks you to trust the developer: Settings > General > VPN & Device Management > your Apple ID > Trust.
7. Open PhotoTidy. Tap **Scan my photos** and allow photo access.

To try it in the simulator instead: pick any iPhone simulator at the top of Xcode and press Run. The simulator has a few sample photos.

Run the unit tests: **Product > Test** (or Command-U). You should see 23 tests pass.

### Notes

- On a free Apple ID, the app stops opening after 7 days. Connect the phone and press Run again.
- The scan reads each photo once at 256 px, then reads original bytes only for photos that share a pixel size with another photo. On a large library give it a minute or two.
- If your iPhone uses **Optimize iPhone Storage**, some photos live only in iCloud. The app asks iOS to download them when needed, so the scan can use mobile data or Wi-Fi.
- If you allow **Limited** photo access, the app only sees the photos you chose in the picker. Pick "Allow Full Access" for a full scan.

## Tests

```bash
# Run them in Xcode: Product > Test (Command-U), or:
xcodebuild test -project PhotoTidy.xcodeproj -scheme PhotoTidy -destination 'platform=iOS Simulator,name=iPhone 16'
```

`PhotoTidyTests/TidyCoreTests.swift` has 23 XCTest cases for the pure logic in `TidyCore.swift`:

- exact duplicates: same-size candidate filter, hash grouping, no false groups
- dHash: deterministic, equal hash for the same picture at different sizes, flat or ramp images give 0, tiny images rejected
- Hamming distance and look-alike grouping: time window, distance limit, transitive chains, fewer than two photos
- keeper pick: sharpest, then largest; empty input
- Laplacian sharpness: flat = 0, edges beat blur, tiny buffer rejected
- brightness: black, white, half, empty
- size estimate and byte formatting
- report text with and without deleted photos

## What I ran and what I did not

- **Ran for real:** the 23 unit tests on `TidyCore.swift` with Swift 6.0.3 on Linux (`swift test`, 23/23 passed). `ScanModels.swift` typechecked with the same compiler. The Xcode project file was checked by script: 47 objects, every reference points to a real object, braces and parentheses balanced.
- **Did not run:** the app itself. The build machine has no macOS, no Xcode, no iPhone simulator, no UIKit or PhotoKit. So `ContentView.swift`, `Components.swift`, `PhotoLibrary.swift`, `ScanStore.swift` and `PhotoTidyApp.swift` were written but **never compiled**. There may be small compile errors or UI bugs on the first build. If Xcode shows a red error, send me the message text and I will fix it.
- **Did not run:** the Xcode test target with `xcodebuild`. Only the same test file and `TidyCore.swift` were run through `swift test` on Linux, with a temporary package file (that file is not in the repo).
- **Did not test:** real photos. The blurry threshold (80), the dark threshold (0.10), the look-alike distance (8) and the 15-minute window are chosen from reasoning and from the test images, not tuned on a real library. They are all in `ScanRules`, in one file, and easy to change after you look at your own results.
- **Did not test:** PhotoKit calls (permission, thumbnails, original data, delete). These use the public iOS APIs as written, but they only run on a real device or simulator.

## Honest limits

- **Blur is a formula, not a taste.** A dark concert photo or a soft portrait can score low. PhotoTidy shows the photo next to the score; you decide.
- **Dark is a simple average.** A moody night shot is not junk. The list is offered, not auto-selected.
- **dHash is not AI.** It compares brightness patterns on a 9×8 grid. A cropped, rotated or colour-shifted copy can get a different hash and be missed. Two different photos taken in the same place within 15 minutes can look close and be grouped wrongly.
- **Exact duplicates need the full file.** Hashing reads the original bytes, so iCloud-only photos must download first. Only photos that share a pixel size are hashed, which keeps this fast.
- **Sizes are estimates** (about 0.35 bytes per pixel), except for exact duplicates, where the real file size is used.
- **Photos only.** Videos, Live Photo motion parts, hidden albums and other apps' files are not scanned.
- **iPhone only.** The project targets iPhone (iOS 16+), not iPad.
- **No undo inside the app.** The undo is iOS's Recently Deleted folder (30 days).
- **One scan at a time.** A big library takes time; progress is shown while it runs. If you leave the app, the scan stops.

## Project files

```
photo-tidy/
├── PhotoTidy.xcodeproj/project.pbxproj     Xcode project (app + test target), hand-written
├── PhotoTidy/
│   ├── PhotoTidyApp.swift                  app entry point
│   ├── Models/ScanModels.swift             PhotoItem, PhotoGroup, ScanRules (thresholds)
│   ├── Logic/TidyCore.swift                pure logic: hashes, grouping, sharpness, report
│   ├── Services/PhotoLibrary.swift         PhotoKit: permission, fetch, thumbnail, data, delete, grayscale
│   ├── Store/ScanStore.swift               scan pipeline, selection, delete, report
│   └── Views/
│       ├── ContentView.swift               main screen: intro, progress, results, bottom bar, alerts
│       └── Components.swift                ThumbnailView, PhotoTile, GroupCard
├── PhotoTidyTests/TidyCoreTests.swift      23 XCTest cases for TidyCore
├── LICENSE                                 MIT
└── README.md
```

## How to talk about this on a resume

- Built a native iOS app in SwiftUI and PhotoKit that scans the on-device photo library and finds exact duplicates (SHA-256 of original file bytes), look-alikes (64-bit dHash fingerprint with a time window, union-find clusters), blurry photos (Laplacian variance) and dark shots (average brightness), on a 256 px grayscale copy per photo.
- Picked the best photo in each group automatically (sharpest, then largest) and moved only the user-selected extras to Recently Deleted through `PHPhotoLibrary.performChanges`, with a confirmation step and a shareable text report.
- Kept the scan fast: each photo is decoded once at low resolution, and only photos that share a pixel size are read at full size for hashing.
- Wrote the core logic as pure Swift with no UIKit or PhotoKit dependency, and covered it with 23 XCTest cases (hash determinism, grouping rules, keeper pick, sharpness, formatting, report).
