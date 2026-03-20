# excalidrawrender

Renders `.excalidraw` files to PNG using WKWebView (headless WebKit).

- No Chromium, no Playwright, no `node-canvas` native dependencies
- macOS only (uses Apple's WebKit engine)
- Same distribution model as [pptxrender](https://github.com/brucelane/pptxrender)

## Build

Requires: Xcode command line tools, Bun

```bash
make all
```

This runs two steps:
1. `bun build` - bundles `@excalidraw/utils` into a single IIFE JS file
2. `swiftc` - compiles the Swift CLI binary

## Install

```bash
make install
```

Copies `excalidrawrender` to `/usr/local/bin/` and `excalidrawrender-bundle.js`
to `/usr/local/share/excalidrawrender/bundle.js`.

Alternatively, keep both files in the same directory - the binary resolves the
bundle relative to itself first.

## Usage

```bash
excalidrawrender --in-path drawing.excalidraw --out-path output.png
excalidrawrender --in-path drawing.excalidraw --out-path output.png --scale 2.0
excalidrawrender --in-path drawing.excalidraw --out-path output.png --transparent-background
excalidrawrender --in-path drawing.excalidraw --out-path output.png --dark-mode
excalidrawrender --in-path drawing.excalidraw --out-path output.png --dark-mode --transparent-background
excalidrawrender --json '{"inPath":"drawing.excalidraw","outPath":"output.png","scale":2,"transparentBackground":true,"darkMode":true}'
```

Flags:

- `--transparent-background` exports with alpha instead of a solid canvas fill
- `--dark-mode` exports using the dark theme and a dark canvas background

JSON mode:

- `--json` accepts a single JSON object with the same parameters as the flags
- If both JSON and flags are provided, JSON wins for the fields it supplies

## Test

```bash
make all
./excalidrawrender --in-path sample.excalidraw --out-path /tmp/sample.png
open /tmp/sample.png
```

## How it works

1. Reads the `.excalidraw` JSON file
2. Writes a minimal HTML harness that loads `excalidrawrender-bundle.js`
   (a compiled build of `@excalidraw/utils`)
3. Loads the HTML into a headless `WKWebView`
4. The JS calls `exportToBlob()` and posts the base64 PNG back via
   `window.webkit.messageHandlers`
5. Swift receives the message, decodes the base64, writes the PNG

## Used by

[Chisel](https://github.com/brucelane/chisel) - `visually_inspect_file` tool
