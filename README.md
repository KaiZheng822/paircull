<img src="Icon.png" width="112" alt="PairCull loupe">

# PairCull

A native Mac app for photographers who shoot RAW + JPEG. Review a shot once and choose whether to keep the camera JPEG, send the RAW to your editor, or skip it.

[Download the macOS preview](https://github.com/KaiZheng822/paircull/releases/tag/v0.1.1) · macOS 13+ · Apple silicon and Intel · MIT

Extract the universal ZIP and drag PairCull into Applications. This early build is ad hoc signed and has no Apple notarization. macOS may block downloaded builds. You can also build it locally.

## Open a shoot

1. Choose a folder when PairCull launches. It scans subfolders for JPEG and RAW files. Use **File → Open Folder** (⌘O) to change shoots.
2. If the RAW files live elsewhere, use **File → Choose RAW Folder** (⇧⌘O) and choose their folder. PairCull scans the entire selected archive, so unrelated RAWs there will also appear as missing JPEGs.
3. Click **Report** to see paths for missing counterparts and duplicate names. Click **Rescan** after connecting a drive or adding files.

PairCull pairs unique filename stems, ignoring case. For example, IMG_0172.JPG pairs with IMG_0172.CR3. It cannot tell whether two files with the same name came from different cameras. Use a separate folder per shoot. Duplicate stems are displayed individually. Actions requiring an unavailable counterpart are disabled.

JPEGs are used for paired previews. RAW-only previews depend on macOS camera support. Recognized extensions include JPG, JPEG, DNG, CR2, CR3, NEF, NRW, ARW, RAF, RW2, ORF, PEF, SRW and RAW.

## Review

| Default | Tier | Output under ~/Desktop/PairCull |
| --- | --- | --- |
| 1 | Skip | No copy |
| 2 | Edit | Original RAW in edit |
| 3 | Save | Original JPEG in save |
| 4 | Share | Original JPEG in share |

**Tiers & keys** lets you enable any two to four of these actions and assign a letter or digit to each. Disabled picks remain saved and are excluded from export.

- **0** clears a pick. The arrow keys navigate. **S** toggles a snapshot of Share picks.
- Pinch to zoom and scroll with two fingers or drag to pan. Double-click, Space or Z toggles actual pixels. F fits the photo.
- **Return** prepares the full batch, including picks outside Share review. PairCull checks the folder inventory again and compares each copy with its source. If a previous output folder exists, you can approve renaming it to preserve its contents. Reserve Desktop/PairCull for exports.

Picks are stored locally in Mac preferences, keyed by shoot path and filename. Moving a folder changes its identity. A legacy .paircull.json in the shoot folder can seed the initial picks. PairCull does not upload photos or delete camera originals.

## Build and test

Install the Xcode Command Line Tools, then run these commands in the repository.

```sh
./build.sh
open .build/PairCull.app
```

Run `./release.sh` to test pairing, settings and exports and build the universal ZIP in `.build/release`.
