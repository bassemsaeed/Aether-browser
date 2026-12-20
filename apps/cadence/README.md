# Cadence

A clean, modern Flutter music player, local library manager, and YouTube / YouTube Music audio downloader for Android — powered by native **NewPipeExtractor v0.27.2** + **OkHttp 4.12** and Android's built-in **MediaStore** / **MediaMetadataRetriever**, packaged as **~12 MB split-per-ABI obfuscated APKs**.

## Features

- **Playback & Queue** — Gapless background audio (`just_audio` + `audio_service` + `audio_session`), lock-screen/notification controls, headphone-unplug pause, playback speed (`0.5×–2.0×`), sleep timer, drag-to-reorder queue, swipe-to-skip & dismiss mini player, and synced LRCLIB lyrics with tap-to-seek.
- **YouTube & YouTube Music Search & Download** — Native Kotlin `NewPipeExtractor v0.27.2` + `OkHttp 4.12` engine with chunked 9.5 MB HTTP Range downloads, `.part` resume, retry backoff, foreground service + WakeLock reliability, playlist batch picking, offline high-res cover art, and `ACTION_SEND` share-sheet support. Zero bundled Python or FFmpeg bloat.
- **Local Music Library** — Native Android `MediaStore` device scan (with proper Android 13+ audio / legacy storage permissions), native `ACTION_OPEN_DOCUMENT` multi-audio picker with `MediaMetadataRetriever` tag & embedded cover extraction, `content://` playback support, albums/artists/playlists/favorites, drag-to-reorder playlists, metadata editing, sorting, filtering, and JSON backup export/import.
- **Expressive UI & Customization** — Material 3 with Dark / Light / True AMOLED Black themes, 6 curated accent palettes plus Album-Art & System Dynamic Color, shape styles (`Soft` / `Balanced` / `Sharp`), mini player styles (`Floating` / `Docked`), Now Playing artwork motion (`Breathe` / `Vinyl` / `Static`), animated equalizer bars, tactile scrubber, haptics, and reduce-motion toggle.
- **Studio Sound FX & 100% Native DSP** — Zero-bloat Kotlin `AudioFxEngine` attached to ExoPlayer's live `audioSessionId` (`Equalizer`, `BassBoost`, `Virtualizer`, warm `EnvironmentalReverb` with `PresetReverb` fallback, and `LoudnessEnhancer` headroom compensation), interactive draggable cubic-spline EQ curve, and vinyl-linked Speed/Pitch presets (**Slowed + Reverb**, **Daycore**, **Sped Up**, **Bass Boost**, **Warm Tape**, **Vocal Focus**, **Spatial Hall**).
- **Locked-120fps GPU Lyrics** — Isolated `ValueNotifier` updates, GPU-only `Transform.scale` + `Opacity` (zero text re-layout), `Scrollable.ensureVisible` sync, manual-scroll pause + `Sync` pill, `ShaderMask` edge fade, expand/collapse mode, and an `Aa` style customizer (`Fluid` / `Centered` / `Spotlight`, `Spring` / `Silk` / `Snap`, size, karaoke sweep, depth blur, timing offset).
- **Architecture** — `flutter_riverpod` (`3.5.0`) with strict `ref.onDispose` cleanup, `go_router` (`18.2.1`) with `StatefulShellRoute.indexedStack`, Android OS SQLite (`sqflite`) with WAL mode & foreign keys, adaptive + Android 13+ monochrome launcher icons, R8 shrinking, and Dart AOT obfuscation.

## Downloads

Grab the APK matching your device ABI from [Releases (`cadence-v1.1.0`)](https://github.com/bassemsaeed/Aether-browser/releases/tag/cadence-v1.1.0):

| APK | Architecture | Size |
| :--- | :--- | ---: |
| `cadence-v1.1.0-arm64-v8a.apk` | 64-bit ARM (most modern phones) | 12.2 MB |
| `cadence-v1.1.0-armeabi-v7a.apk` | 32-bit ARM | 11.7 MB |
| `cadence-v1.1.0-x86_64.apk` | x86_64 / emulators | 12.4 MB |

## Build From Source

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/debug-info
```

### Signing Note

Release builds currently use debug signing keys in `android/app/build.gradle.kts` for immediate sideloading. Configure a private keystore via `key.properties` before distributing on app stores.
