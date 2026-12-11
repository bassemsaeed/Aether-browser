<p align="center">
  <img src="assets/aether_icon.png" width="110" style="border-radius: 24px;" alt="Aether Browser Icon" />
</p>

# Aether Browser

A clean, Zen-inspired Android browser powered by **Flutter** and **Mozilla GeckoView 162** (the Firefox 162 engine) with real Firefox WebExtensions, a built-in uBlock-class network & cosmetic ad blocker, Workspaces with container isolation, Split View, Zen Glance, and automatic RAM unloading.

## Key Features

- **Zen Vertical Sidebar** (left or right side): Global **Essentials** grid, workspace **Pinned Tabs** (with one-tap Reset to Pinned URL), recursive collapsible **Tab Folders** with drag-and-drop, Today tabs with one-tap **Sweep**, and a bottom Workspace Icon Dock.
- **Workspaces with Container Isolation, Locked Spaces & Space Routing:** Separate cookie jars per Space via GeckoView `contextId`, PIN-locked Spaces with 5-minute auto-relock, and regex domain auto-routing.
- **True Split View & Zen Glance:** Dual live GeckoView panes (stacked or side-by-side with draggable splitter) and floating **Glance** link previews that expand into full tabs with zero reload.
- **Compact Mode & Floating Slash Command Bar:** Edge-to-edge distraction-free mode plus a translucent Spotlight bar supporting `/compact`, `/split`, `/sleep`, `/sweep`, `/zap`, `/reader`, `/dark`, and `/lock`.
- **Built-in Aether Shield (uBlock-Class Ad Blocker):** In-process `declarativeNetRequest` network blocking + user-origin cosmetic filtering + scoped YouTube ad guard + custom uBlock-syntax rules (`||domain.com^`, `##.selector`) + per-site power toggle + GeckoView Strict ETP & HTTPS-Only.
- **Zen Boosts & Element Zapper:** Per-site font, text scale, brightness, contrast, Force Dark, custom CSS, and tap-to-zap annoyance remover.
- **Real Firefox WebExtensions:** One-tap curated store (uBlock Origin, Dark Reader, SponsorBlock, Consent-O-Matic, Violentmonkey, Privacy Badger) + `.xpi` install support on `addons.mozilla.org`.
- **Memory & APK Optimizations:** Automatic idle tab unloader (disk-backed `SessionState` save/restore), `onTrimMemory()` eviction, `lowMemoryDetection`, selective background media suspension, tightened R8 shrinking, and compressed split-per-ABI APKs.

## Installing on Android

Download the APK for your device architecture from the **Releases** page:
- **`app-arm64-v8a-release.apk`** — Most modern Android phones (recommended)
- **`app-armeabi-v7a-release.apk`** — Older 32-bit ARM Android devices
- **`app-x86_64-release.apk`** — Android emulators / x86_64 tablets

Requires Android 8.0 (API 26) or newer.

## Building from Source

```bash
flutter pub get
flutter test
flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/app/outputs/symbols
```
