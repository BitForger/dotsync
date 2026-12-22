# DotSync brand assets

| File | Use |
|------|-----|
| `logo-light.svg`, `logo-dark.svg` | Mark and name, for light and dark backgrounds |
| `mark.svg`, `mark.png` | Colour mark on a transparent background |
| `mark-mono.svg` | Single-colour mark; takes the text colour when inlined |
| `app-icon.png` | Rendered app icon, for web pages and release notes |
| `menubar.svg`, `menubar-attention.svg`, `menubar-offline.svg` | 18 pt menu bar templates: ready, needs attention, and iCloud Drive off |
| `social-preview.png` | GitHub social preview, 1280 × 640 |
| `generate.swift` | Regenerates all of the above except `app-icon.png`, plus the app icon source |

The app icon itself is `dotsync/AppIcon.icon`, which opens in Icon Composer. The app uses copies of the menu bar templates in `dotsync/Assets.xcassets`; the generator writes both.

## Colours

| Role | Values |
|------|--------|
| Top band | `#7DFFE0` to `#25C3DB` |
| Middle band | `#0E6DB4` to `#62D2FB` |
| Bottom band | `#0B4FA3` to `#3FB0FA` |
| Background | `#24477A` to `#081731` |
| Name, on light / on dark | `#0B1F3F` / `#F2F7FF` |

## Regenerating

Download [Sora](https://fonts.google.com/specimen/Sora) (SIL Open Font License), then from the repo root:

```sh
swift branding/generate.swift /path/to/Sora.ttf
"$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool" \
  dotsync/AppIcon.icon --export-image \
  --output-file branding/app-icon.png --platform macOS --rendition Default \
  --width 512 --height 512 --scale 2
```

The name is stored as outlines, so nothing needs the font installed.
