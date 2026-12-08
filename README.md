# Ambient App

Minimal binaural beats synthesizer and layered ambient soundscape Progressive Web App built in **Dart / Flutter** and hosted on GitHub Pages.

**Live App:** https://kliscers.github.io/ambient_app/

## Features

- **Real-Time Binaural Beats:** Pure stereo sine-wave synthesis (`f_L = f_c - f_b/2`, `f_R = f_c + f_b/2`) using the Web Audio API with strict L/R isolation (`ChannelMergerNode`) and smooth click-free transitions.
- **Multi-Layer Ambient & Colored Noise Mixer:** Mix *Steady Rain*, *Distant Thunder*, *Ocean Waves*, *Forest Wind*, *Fireplace*, *White Noise*, *Pink Noise*, and *Brown Noise* independently alongside or without binaural beats.
- **Curated & Custom Presets:** 7 brainwave presets (Delta through Gamma) + 3 pure ambient presets (*Rainy Mood*, *Coastal Surf*, *Cozy Cabin*), plus local custom mix saving.
- **Expressive Configuring, Minimal Playing:** Full mixer controls when setting up, transitioning to a serene minimal view with a subtle breathing animation during playback.
- **Headphone Play/Pause Support:** Integrates with the Web Media Session API and a silent `<audio>` anchor so Bluetooth and wired headset Play/Pause buttons pause and resume sessions cleanly.
- **Installable PWA & Android-Ready Architecture:** Offline-capable service worker (`web/sw.js`), standalone Web App Manifest, and platform-isolated `AudioEngine` boundary ready for a future native Android implementation.

## Local Development

```bash
flutter pub get
flutter run -d chrome
```

## Presubmits

Run all CI checks locally before pushing:

```bash
./tool/presubmit.sh
```

## GitHub Pages Deployment

Pushes to `main` automatically build and deploy the PWA to https://kliscers.github.io/ambient_app/ via `.github/workflows/deploy.yml` (ensure GitHub Pages is configured to use **GitHub Actions** as its source in repository settings).
