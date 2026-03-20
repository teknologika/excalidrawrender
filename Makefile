.PHONY: all bundle binary install clean

BUN_TMPDIR := $(CURDIR)/.tmp
BUN_HOME := $(CURDIR)/.home
BUN_CACHE_DIR := $(CURDIR)/.cache/bun
SWIFT_MODCACHE := /tmp/excalidrawrender-swift-modcache
SWIFT_SDK := /Library/Developer/CommandLineTools/SDKs/MacOSX14.4.sdk

all: bundle binary

bundle:
	mkdir -p $(BUN_TMPDIR) $(BUN_HOME) $(BUN_CACHE_DIR)
	TMPDIR=$(BUN_TMPDIR) HOME=$(BUN_HOME) XDG_CACHE_HOME=$(CURDIR)/.cache \
	  bun install --cache-dir=$(BUN_CACHE_DIR)
	TMPDIR=$(BUN_TMPDIR) HOME=$(BUN_HOME) XDG_CACHE_HOME=$(CURDIR)/.cache \
	  bun build \
	  --outfile excalidrawrender-bundle.js \
	  --target browser \
	  --format esm \
	  bundle-src/index.ts

binary:
	mkdir -p $(BUN_TMPDIR) $(SWIFT_MODCACHE)
	TMPDIR=$(BUN_TMPDIR) swiftc -sdk $(SWIFT_SDK) -module-cache-path $(SWIFT_MODCACHE) \
	  -target arm64-apple-macos14.4 \
	  excalidrawrender.swift \
	  -o excalidrawrender \
	  -framework WebKit \
	  -framework AppKit

install: all
	cp excalidrawrender /usr/local/bin/
	mkdir -p /usr/local/share/excalidrawrender
	cp excalidrawrender-bundle.js /usr/local/share/excalidrawrender/bundle.js

clean:
	rm -f excalidrawrender excalidrawrender-bundle.js
