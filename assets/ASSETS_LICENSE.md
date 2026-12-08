# Audio Assets & License Registry

This file tracks every audio file committed under `assets/audio/`.
The CI presubmit (`tool/check_assets.dart`) verifies that every audio file in
`assets/audio/` is listed here with an approved license (CC0 / Public Domain or CC-BY 4.0)
and respects size budgets (≤ 2.5 MB per track, ≤ 15 MB total).

## Default Procedural Soundscapes

All 8 starter ambient layers (*Steady Rain*, *Distant Thunder*, *Ocean Waves*,
*Forest Wind*, *Fireplace*, *White Noise*, *Pink Noise*, and *Brown Noise*) are
synthesized locally in real time using pure Dart DSP and the Web Audio API with
zero bundled audio files (0 KB).

## Drop-In Recorded Loops (Optional)

To override any natural soundscape with a real CC0 field recording, place a
normalized (`-16 LUFS`), seamless M4A (AAC-LC) loop in `assets/audio/` using the
matching track ID filename (e.g., `assets/audio/steady_rain.m4a`,
`assets/audio/ocean_waves.m4a`) and document it in the table below:

| File | Author | Source URL | License |
| :--- | :--- | :--- | :--- |
| *(none committed yet)* | — | — | — |
