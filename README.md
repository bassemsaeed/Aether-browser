# Aether Apps Monorepo

A unified multi-app repository hosting custom mobile & desktop apps, each cleanly isolated under `apps/<app-name>/` with namespaced GitHub Releases (`<app-name>-vX.Y.Z`).

## Apps

| App | Platform | Engine / Stack | Latest Release |
| :--- | :--- | :--- | :--- |
| [**Aether Browser**](apps/aether-browser/) | Android (API 26+) | Flutter + Mozilla GeckoView 162 | [v1.0.0 APKs](https://github.com/bassemsaeed/Aether-browser/releases/tag/aether-browser-v1.0.0) |

## Repository Layout

```text
.
├── README.md
└── apps/
    └── aether-browser/     # Zen-inspired Flutter + GeckoView 162 Android browser
```

## Adding Future Apps

Place each new project under `apps/<new-app-name>/` and publish its artifacts under a namespaced tag `<new-app-name>-v1.0.0` on the Releases page.
