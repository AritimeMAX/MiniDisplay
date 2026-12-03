# MiniDisplay

A lightweight native macOS menu bar utility (~2.5 MB, Apple Silicon) for controlling display brightness, volume, resolution, HiDPI, refresh rate, and DDC/CI input sources.

## Features

- **Brightness**: Native Apple `DisplayServices` for built-in/Apple panels, hardware DDC/CI (`VCP 0x10`) for external monitors (with `0x37` / `0xB7` MCDP adapter fallback), and Gamma table software dimming fallback.
- **Volume & Mute**: Automatic DDC/CI hardware volume (`VCP 0x62` / `0x8D`) for HDMI/DP monitors when macOS disables CoreAudio volume, and CoreAudio (`VirtualMainVolume` / `VolumeScalar`) for standard audio devices.
- **Resolution, HiDPI & Refresh Rate**: Control Center style pill slider with drag preview, expandable resolution list, HiDPI toggle, and dedicated refresh rate selector.
- **Input Source Switching & Global HotKeys**: DDC/CI input source (`VCP 0x60`) switching with customizable visibility (hide unused ports) and Carbon global hotkeys (no Accessibility permission required).
- **Zero Background Polling**: Pure SwiftUI + AppKit menu bar app (`LSUIElement`), right-click the menu bar icon to refresh or quit.

## Build

Requires macOS 13+ and Swift 5.9+ (Xcode Command Line Tools).

```bash
./build_app.sh
```

This builds and ad-hoc signs `MiniDisplay.app`. Move it to `/Applications` to use it as a regular app.

## License

MIT
