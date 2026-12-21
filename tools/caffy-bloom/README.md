# Caffy bloom wordmark

`generate.py` writes `Caffy/Resources/CaffyBloom.json`, the animated "caffy" wordmark: five pebbles (record-red, sleeve-teal, sunset-mustard) land along the baseline, each Fascinate letter blooms up out of its pebble, bottom to top, then each letter hops two or three times at its own pace and comes to rest. 2.5 s at 60 fps, on a transparent background.

In the app it's `CaffyBloomWordmark` (`Caffy/Views/Shared/CaffyBloomWordmark.swift`), also used on the launch screen, where it plays faster (about 1.6 s) while the record spins.

## Regenerating

Edit the timings, pebbles or hops in the script, then:

    python3 tools/caffy-bloom/generate.py

The letter outlines come from `glyphs.json`, laid out by CoreText in Fascinate exactly as the app lays out the wordmark. Rerun this only if the font or the wordmark's text changes:

    swift tools/caffy-bloom/extract_glyphs.swift

If the comp's size, pen or baseline change (the script prints them), update `compSize` and `penInComp` in `CaffyBloomWordmark.swift`; `CaffyBloomWordmarkTests` checks the size.

## Notes

- Fascinate draws "ff" as one ligature. The script splits it where the two f's meet, so each f has its own pebble and hops, and the halves rejoin exactly at rest.
- The comp is 678 × 357 px: the wordmark at 224 px (56 pt × 4), with the pen at x 24 and the baseline at y 280. The space above the letters is room for the hops.
- Letters are ink #1C1C1C. Their fills are all named `Letter Fill`, so a player can recolour them (the app does, through the keypath `**.Letter Fill.Color`).
- Markers: `play` (frames 0–150) and `still` (frame 150, the wordmark at rest, for reduced motion).

## On the web

Copy `CaffyBloom.json` next to the page. With [lottie-web](https://github.com/airbnb/lottie-web):

```html
<div id="caffy-wordmark" role="img" aria-label="Caffy" style="width: 340px; aspect-ratio: 678 / 357"></div>
<script src="https://cdn.jsdelivr.net/npm/lottie-web@5.12.2/build/player/lottie.min.js"></script>
<script>
  const reduceMotion = matchMedia('(prefers-reduced-motion: reduce)').matches;
  const wordmark = lottie.loadAnimation({
    container: document.getElementById('caffy-wordmark'),
    renderer: 'svg',
    loop: false,
    autoplay: !reduceMotion,
    path: '/CaffyBloom.json',
  });
  // With reduced motion, show the wordmark at rest.
  if (reduceMotion) wordmark.addEventListener('DOMLoaded', () => wordmark.goToAndStop(150, true));
</script>
```

Or with the dotLottie web player:

```html
<script src="https://unpkg.com/@lottiefiles/dotlottie-wc@latest/dist/dotlottie-wc.js" type="module"></script>
<dotlottie-wc src="/CaffyBloom.json" autoplay style="width: 340px; aspect-ratio: 678 / 357"></dotlottie-wc>
```

The background is transparent, so it sits on any colour. On a dark background the ink letters won't show: recolour the `Letter Fill` fills (in lottie-web's SVG they are the `fill` of each letter's path), or ask for a cream copy.
