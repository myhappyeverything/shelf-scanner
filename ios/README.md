# Shelf Scanner — iOS (native)

Native iOS rebuild of the shelf book-finder. Live, on-device OCR via Apple's
**VisionKit** (`DataScannerViewController`) + fuzzy title matching, with a
planned cloud "Search harder" fallback for the hard spines.

Bundle id: `com.pocketlibraries.shelfscanner`

## Why native

The web prototype fought Tesseract.js (manual rotation, contrast, box mapping).
Apple's on-device text recognition handles orientation, focus, and tracking for
us, reads stylized spines far better, and is free / offline / private.

## Build & run

The Xcode project is generated with [XcodeGen](https://github.com/yonsson/XcodeGen)
from `project.yml`.

```bash
cd ios
xcodegen generate     # regenerate ShelfScanner.xcodeproj after changing project.yml
open ShelfScanner.xcodeproj
```

Then in Xcode: select your iPhone, set your Team under
**Signing & Capabilities**, and Run.

> **Live scanning needs a real device.** `DataScannerViewController` requires a
> camera + Neural Engine, so it does not run in the Simulator — the app shows a
> "run on a device" placeholder there. The UI and matching logic do build and
> run in the Simulator.

## Structure

| File | Role |
|---|---|
| `ShelfScanner/ContentView.swift` | Main UI: title field, scanner area, status bar, Search-harder button |
| `ShelfScanner/DataScannerView.swift` | VisionKit live-scanner wrapper + highlight overlay |
| `ShelfScanner/FuzzyMatcher.swift` | Title matching (Levenshtein + substring), ported from the web version |
| `ShelfScanner/CloudFallback.swift` | Stub for the Claude-vision fallback (needs an API key) |

## Next steps

- Wire up `CloudFallback` (needs an Anthropic API key; keep it out of the binary).
- Replace the free-text title field with a pick-from-your-library flow.
