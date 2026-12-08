<p align="center">
  <img src="assets/icon/app_icon.png" width="128" alt="Daylight Sound Lab icon">
</p>

<h1 align="center">Daylight Sound Lab</h1>

<p align="center">
  A free, open-source <b>desktop audio workbench</b> for <b>cleaning up voice recordings</b> — see the waveform and spectrum, find the filter chain that works, save it as a preset and apply it to a whole folder.
</p>

<p align="center">
  <a href="https://github.com/jejezz/daylight-sound-lab-flutter/releases/latest"><img src="https://img.shields.io/github/v/release/jejezz/daylight-sound-lab-flutter?style=flat-square&color=4c9dff" alt="Latest release"></a>
  <a href="https://github.com/jejezz/daylight-sound-lab-flutter/releases"><img src="https://img.shields.io/github/downloads/jejezz/daylight-sound-lab-flutter/total?style=flat-square&color=7c5cff" alt="Downloads"></a>
  <img src="https://img.shields.io/badge/platform-macOS%20%C2%B7%20Windows%20%C2%B7%20Linux-34d399?style=flat-square" alt="macOS · Windows · Linux">
  <img src="https://img.shields.io/badge/built%20with-Flutter-02569b?style=flat-square" alt="Flutter">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/jejezz/daylight-sound-lab-flutter?style=flat-square" alt="MIT license"></a>
</p>

<p align="center">
  <b>English</b> · <a href="README.ko.md">한국어</a>
</p>

<p align="center">
  <img src="docs/screenshots/demo.gif" width="720" alt="Daylight Sound Lab demo: pick the Voice enhance preset, save the change, and the noise and hum drop away">
</p>

## Features

- **See what's in the sound** — zoomable waveform and spectrogram (linear or log frequency, FFT 512–16384, four windows), loudness in LUFS / LRA / true peak with clip markers, and a range spectrum that picks out hum and whistles
- **Clean it up** — adaptive noise reduction from a noise sample, RNNoise voice denoising, hum removal that finds 50/60 Hz by itself, and 16 filters from EQ and de-esser to gate, compressor and true-peak limiter, plus peak or LUFS normalization and fades
- **Try without losing anything** — preview filters live while playing; every saved change is rebuilt from the original plus its settings, kept in a history you can step through, and restored the next time you open the file
- **Edit the timeline** — cut, keep, silence or insert silence on a selection snapped to zero crossings; trim silence at the ends and shorten long pauses, previewed on the waveform before anything is cut
- **Presets and batch** — nine built-in presets (podcast, voice enhance, AI voice cleanup…) and your own; run one over many files at once and see each result's loudness
- **Record, play, export** — record from any input, play at 0.5–2× without changing pitch, export WAV (16/24/32-bit float) or FLAC at 44.1–96 kHz
- **Light & dark, English & 한국어** — follows the system, or pick one in Settings

<p align="center">
  <img src="docs/screenshots/player.png" width="360" alt="Player screen in light and dark themes: waveform, spectrogram and loudness of a cleaned interview, with the change history on the left">
  <img src="docs/screenshots/spectrum.png" width="360" alt="Range spectrum of a pause between words: 50 Hz hum and its harmonics marked as peaks, ready to send to hum removal">
</p>

## Install

Download from [**Releases**](https://github.com/jejezz/daylight-sound-lab-flutter/releases/latest):

| OS | File |
|---|---|
| Windows 10/11 (x64) | `DaylightSoundLab-<version>-windows-x64-setup.exe` |
| Linux (x64) | `DaylightSoundLab-<version>-linux-x64.tar.gz` — extract and run `./install.sh` (`--remove` to uninstall) |
| macOS 12.0+ | No signed build yet — build from source (see [Development](#development)) |

**Windows:** the installer isn't code-signed yet, so SmartScreen says "Windows protected your PC" — choose **More info → Run anyway**.

Each release has a `SHA256SUMS.txt` file to check the download against.

Reads WAV, AIFF, CAF, FLAC, MP3, AAC/M4A (including ALAC) and OGG Vorbis.

## How it works

The screen is Flutter; the audio engine is Rust, joined with [flutter_rust_bridge](https://github.com/fzyzcjy/flutter_rust_bridge). A decoder thread (Symphonia → noise reduction → time stretch → resampler) feeds a lock-free ring buffer that the output callback only reads — no locks or allocation in the audio thread. The same filter chain runs in that callback for live preview and in the export pipeline for saving, so what you hear is what you get. A change is never stacked on another: each one is the original plus a set of settings, which is what lets a preset found on one file give the same result on the next.

## Development

Needs Flutter (stable) and a Rust toolchain ([rustup](https://rustup.rs)); `flutter build` calls cargo through `rust_builder/`. On Linux also install `libasound2-dev`.

```bash
flutter pub get
flutter run -d windows   # or macos, linux
cd rust && cargo test    # engine tests, no audio device needed
```

The Dart-facing API lives in `rust/src/api/`. After changing it, regenerate the bindings with `flutter_rust_bridge_codegen generate` (version 2.13.0) and commit `lib/src/rust/` and `rust/src/frb_generated.rs` with it. Architecture notes are in [CLAUDE.md](CLAUDE.md); what's left before 1.0 is in [docs/TODO.md](docs/TODO.md).

Releasing: `scripts/bump-version.sh patch`, merge, then tag `vX.Y.Z`. On each supported OS run `scripts/package.sh --upload vX.Y.Z` from the tag (Windows: Git Bash), then publish the draft with `gh release edit vX.Y.Z --draft=false`. Rules: [application-release-templates/conventions](https://github.com/jejezz/application-release-templates/tree/main/conventions).

## Credits

- Font: [Gowun Dodum](https://github.com/yangheeryu/Gowun-Dodum) (SIL OFL 1.1)
- Icons: [Icons8](https://icons8.com)
- Voice denoising: [nnnoiseless](https://github.com/jneem/nnnoiseless), a Rust port of [RNNoise](https://github.com/xiph/rnnoise) (BSD-3-Clause)

## License

[MIT](LICENSE) © 2026 Jongyun Ahn

The audio engine links [Symphonia](https://github.com/pdeljanov/Symphonia) (MPL-2.0, used unmodified) and other Rust crates under MIT, Apache-2.0 and similar licenses; the full texts and source links are in the app under **About → Open-source licenses** (generated by `tool/licenses/rust_licenses.py`). Bundled font: [Gowun Dodum](https://github.com/yangheeryu/Gowun-Dodum) (SIL OFL 1.1). UI icons: [Phosphor Icons](https://phosphoricons.com) (MIT).
