# Installing Poppins

Pukka's display type uses Poppins. The app runs and looks reasonable without it — `Font.custom` falls back to the system sans face — but the brand voice in headlines and buttons only lands once the real face is loaded.

## Steps

1. Download Poppins from Google Fonts:
   https://fonts.google.com/specimen/Poppins

2. From the unzipped folder, copy these four TTFs into `Pukka/Pukka/Resources/Fonts/`:

   - `Poppins-Regular.ttf`
   - `Poppins-Medium.ttf`
   - `Poppins-SemiBold.ttf`
   - `Poppins-Bold.ttf`

   Create the `Resources/Fonts/` folder if it doesn't exist. `project.yml` already includes `Pukka/Resources` as an optional folder source, so they'll bundle automatically the next time you build.

3. Rebuild. On launch you should see this in the Xcode console:

   ```
   Loaded Poppins faces: Poppins-Regular, Poppins-Medium, Poppins-SemiBold, Poppins-Bold
   ```

   If you see `Poppins faces missing from bundle: ...` instead, the filenames don't match — Google Fonts ships them with these exact names, but if you grabbed them from somewhere else, rename to match.

## Why the filenames matter

`Info.plist` lists each TTF in `UIAppFonts`. iOS uses that array to register fonts at launch. The strings in the plist must match the on-disk filenames exactly (case included). The PostScript names (used inside `Fonts.swift`) are independent — those come from inside the TTF and follow the Google Fonts convention: `Poppins-Regular`, `Poppins-Bold`, etc.

## Times New Roman

No install. It ships with iOS at:

- `TimesNewRomanPSMT`
- `TimesNewRomanPS-ItalicMT` (the actionable-prompt face)
- `TimesNewRomanPS-BoldMT`
- `TimesNewRomanPS-BoldItalicMT`

## Letter spacing

Canva's "letter spacing -44" is in 1/1000 em units. SwiftUI's `tracking` takes absolute pt, so we convert: -4.4% of font size. Use `.canvaTracking()` (defaults to 17pt body) or `.canvaTracking(forSize:)` if you need it for a non-body size.
