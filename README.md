# 📚 Shelf Scanner

Point your phone's camera at a shelf of books and it highlights the one you're looking for — running **entirely on your device**. No servers, no accounts, no photo uploads.

## How it works

1. You type the title you're hunting for.
2. The live camera feed streams on-screen.
3. Every cycle, a frame is grabbed, preprocessed (grayscale + contrast), and read with on-device OCR ([Tesseract.js](https://github.com/naptha/tesseract.js)) — in both horizontal and vertical (spine) orientations.
4. The detected words are fuzzy-matched against your title (edit-distance based), so garbled OCR like `Gatsy F Scot` still matches *The Great Gatsby*.
5. When it matches, the spine is highlighted on a live overlay.

## Notes & limitations

- **First run downloads ~15 MB** of OCR engine + English data, then it's cached and works offline with zero further data usage.
- OCR runs ~1–3 s per frame, so it samples periodically rather than every frame — pan **slowly**.
- On-device OCR is weaker than cloud OCR on stylized fonts, glare, and steep angles. Fuzzy matching covers a lot, but it won't catch every book every time. More angles = better odds.
- Requires HTTPS for camera access (GitHub Pages provides this).

## Running it

Just open the hosted page on your phone, or serve `index.html` from any static host over HTTPS.

Built as a single self-contained `index.html`.
