# Bundled small emoji

The 24 PNG images under `BridgeChat/Assets.xcassets/emoji-*.imageset/` are
unmodified [Twemoji](https://github.com/jdecked/twemoji) 72 × 72 graphics,
from release [v17.0.3](https://github.com/jdecked/twemoji/releases/tag/v17.0.3).

Twemoji graphics are licensed under [Creative Commons Attribution 4.0
International](https://creativecommons.org/licenses/by/4.0/). Copyright
Twitter, Inc. and other contributors. The complete graphics license is
included in [`THIRD_PARTY_LICENSES/TWEMOJI_CC-BY-4.0.txt`](THIRD_PARTY_LICENSES/TWEMOJI_CC-BY-4.0.txt).
The picker also links to the Twemoji project in the app. These images are
used to choose Unicode emoji, which the app inserts into the chat composer.
They are not submitted as Telegram sticker identifiers.
If an image is unavailable from the app asset catalog at runtime, the picker
shows the same Unicode emoji using the system font so the choice stays visible.
