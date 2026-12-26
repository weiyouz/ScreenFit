# Translating ScreenFit

ScreenFit ships with English, Simplified and Traditional Chinese, Japanese, Korean, German, French and Spanish. Pick a language in **Settings → Appearance → Language**. **System** follows the first supported macOS language and falls back to English. The OS owns its permission dialogs and file chooser controls.

Both AppKit and the settings window use the JSON dictionaries in [UI/locales](../Sources/UUDisplay/UI/locales). They work offline. The app remembers the choice on this Mac. It never changes macOS language preferences or translates device identifiers.

## Add a language

1. Copy [en.json](../Sources/UUDisplay/UI/locales/en.json) to a file named with a BCP 47 language tag. Register the tag and its native name in [Localization.swift](../Sources/UUDisplay/Localization.swift). Add matching script or region rules to `resolve` if needed.
2. Translate the values. Keep the keys, numbers, units, product names and numbered slots such as `{0}`. Slots may move. Use Unicode quotation marks and plain text. The build rejects markup, control characters and missing or duplicate keys.
3. Run `swift scripts/validate-locales.swift` and `./scripts/build.sh` on a Mac. The build also writes a localized InfoPlist.strings file per language.
4. Run `./scripts/test-dashboard.sh`. This opens an isolated, off-screen WebKit view with synthetic data. To review pictures, set `UU_UI_SNAPSHOTS` to a temporary directory before running the test. Check the narrow window, scaling choices, prompts and recovery shortcut.

The language of ScreenFit's controls is independent of the text used to detect UU Remote sessions. UU accessibility labels and existing diagnostic log formats are compatibility inputs. Do not change those when translating the interface. The Chinese `event.*` values also map existing records to their display text.

## Website

Include the same language in [the home page](../website/index.html), [its text](../website/translations.js) and [the library translations](../website/library/text.json). Add both light and dark screenshots using simulated devices. Run `python3 scripts/build-library.py` and `./scripts/test-community.sh`. See [the website guide](../website/README.md) for file names and preview instructions.
