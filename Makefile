APP_NAME = nxLaunch
BUILD_DIR = build
DIST_DIR = dist
APP_BUNDLE = $(DIST_DIR)/$(APP_NAME).app
CONTENTS = $(APP_BUNDLE)/Contents
MACOS_DIR = $(CONTENTS)/MacOS
RES_DIR = $(CONTENTS)/Resources
CODESIGN_IDENTITY ?= -

SRCS = $(shell find Sources -name '*.swift' | sort)

SWIFTC = swiftc
SDK = $(shell xcrun --show-sdk-path)
ARCH = arm64
MIN_OS = 14.0

SWIFT_FLAGS = \
	-sdk $(SDK) \
	-target $(ARCH)-apple-macos$(MIN_OS) \
	-O \
	-swift-version 5 \
	-parse-as-library \
	-framework AppKit \
	-framework QuartzCore \
	-framework GameController \
	-framework CoreHaptics \
	-framework IOKit \
	-framework Network \
	-framework CoreAudio \
	-framework AVFoundation \
	-framework Carbon \
	-framework Security

SOUNDS = $(wildcard Resources/sounds/minimal/*.mp3)
LICENSES = $(wildcard Resources/LICENSES/*)
AVATAR_ASSETS = $(shell find Resources/Assets.xcassets/Avatars -type f 2>/dev/null)

.PHONY: all clean run install install-local test

all: $(APP_BUNDLE)

ICON_SVGS = Resources/nxLaunch.svg Resources/nxLaunch-dark.svg Resources/nxLaunch-tinted.svg
ICONSET_DIR = Resources/Assets.xcassets/AppIcon.appiconset

Resources/AppIcon.icns: $(ICON_SVGS) $(ICONSET_DIR)/Contents.json
	@mkdir -p $(BUILD_DIR)/icon-tmp $(BUILD_DIR)/nxLaunch.iconset
	@for variant in "" "-dark" "-tinted"; do \
		svg="Resources/nxLaunch$$variant.svg"; \
		base="$(BUILD_DIR)/icon-tmp/nxLaunch$$variant.png"; \
		swift -e "import AppKit; let img = NSImage(contentsOfFile: \"$$svg\")!; let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!; NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep); img.draw(in: NSRect(x: 0, y: 0, width: 1024, height: 1024)); NSGraphicsContext.restoreGraphicsState(); let data = rep.representation(using: .png, properties: [:])!; try data.write(to: URL(fileURLWithPath: \"$$base\"))"; \
		sips -z 16 16     "$$base" --out "$(ICONSET_DIR)/icon_16x16$$variant.png" >/dev/null; \
		sips -z 32 32     "$$base" --out "$(ICONSET_DIR)/icon_16x16@2x$$variant.png" >/dev/null; \
		sips -z 32 32     "$$base" --out "$(ICONSET_DIR)/icon_32x32$$variant.png" >/dev/null; \
		sips -z 64 64     "$$base" --out "$(ICONSET_DIR)/icon_32x32@2x$$variant.png" >/dev/null; \
		sips -z 128 128   "$$base" --out "$(ICONSET_DIR)/icon_128x128$$variant.png" >/dev/null; \
		sips -z 256 256   "$$base" --out "$(ICONSET_DIR)/icon_128x128@2x$$variant.png" >/dev/null; \
		sips -z 256 256   "$$base" --out "$(ICONSET_DIR)/icon_256x256$$variant.png" >/dev/null; \
		sips -z 512 512   "$$base" --out "$(ICONSET_DIR)/icon_256x256@2x$$variant.png" >/dev/null; \
		sips -z 512 512   "$$base" --out "$(ICONSET_DIR)/icon_512x512$$variant.png" >/dev/null; \
		cp "$$base" "$(ICONSET_DIR)/icon_512x512@2x$$variant.png"; \
	done
	@cp $(ICONSET_DIR)/icon_*.png $(BUILD_DIR)/nxLaunch.iconset/
	@rm -f $(BUILD_DIR)/nxLaunch.iconset/*-dark.png $(BUILD_DIR)/nxLaunch.iconset/*-tinted.png
	@iconutil -c icns $(BUILD_DIR)/nxLaunch.iconset -o Resources/AppIcon.icns
	@rm -rf $(BUILD_DIR)/icon-tmp $(BUILD_DIR)/nxLaunch.iconset

$(APP_BUNDLE): $(SRCS) Resources/Info.plist Resources/AppIcon.icns $(SOUNDS) $(LICENSES) $(AVATAR_ASSETS)
	@mkdir -p $(MACOS_DIR) $(RES_DIR)/sounds/minimal $(RES_DIR)/LICENSES $(BUILD_DIR)
	$(SWIFTC) $(SWIFT_FLAGS) -o $(MACOS_DIR)/$(APP_NAME) $(SRCS)
	@cp Resources/Info.plist $(CONTENTS)/Info.plist
	@cp Resources/AppIcon.icns $(RES_DIR)/AppIcon.icns
	@xcrun actool Resources/Assets.xcassets --compile $(RES_DIR) --platform macosx --minimum-deployment-target $(MIN_OS) --app-icon AppIcon --output-partial-info-plist $(BUILD_DIR)/assetcatalog_generated_info.plist >/dev/null
	@cp $(SOUNDS) $(RES_DIR)/sounds/minimal/
	@cp $(LICENSES) $(RES_DIR)/LICENSES/
	@codesign --force --sign "$(CODESIGN_IDENTITY)" $(APP_BUNDLE)
	@touch $(APP_BUNDLE)
	@echo "Built $(APP_BUNDLE)"

run: $(APP_BUNDLE)
	open $(APP_BUNDLE)

install: $(APP_BUNDLE)
	@rm -rf /Applications/$(APP_NAME).app
	@cp -R $(APP_BUNDLE) /Applications/$(APP_NAME).app
	@codesign --force --sign "$(CODESIGN_IDENTITY)" /Applications/$(APP_NAME).app
	@echo "Installed /Applications/$(APP_NAME).app"

install-local:
	$(MAKE) CODESIGN_IDENTITY="nxLaunch Local Signing" install

test:
	swift test --scratch-path $(BUILD_DIR)/spm

clean:
	@rm -rf $(BUILD_DIR) $(DIST_DIR)
