APP_NAME := Instead
APP_BUNDLE := dist/$(APP_NAME).app
INSTALL_PATH := /Applications/$(APP_NAME).app
VERSION ?= $(shell git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//' || echo "1.0.0")

.PHONY: help build test run install uninstall package clean

help:
	@echo "Instead — macOS Liquid Glass desktop widget"
	@echo ""
	@echo "  make build      Build dist/Instead.app (release)"
	@echo "  make install    Build, install to /Applications/Instead.app, and launch"
	@echo "  make test       Run Swift unit tests"
	@echo "  make run        Build and launch dist/Instead.app"
	@echo "  make package    Build distributable .dmg and .zip in dist/"
	@echo "  make uninstall  Quit and remove /Applications/Instead.app"
	@echo "  make clean      Remove .build and dist"

test:
	swift test

build:
	VERSION="$(VERSION)" ./scripts/build-app.sh

run: build
	-pkill -x $(APP_NAME) 2>/dev/null || true
	open "$(APP_BUNDLE)"

install: build
	-pkill -x $(APP_NAME) 2>/dev/null || true
	rm -rf "$(INSTALL_PATH)"
	cp -R "$(APP_BUNDLE)" "$(INSTALL_PATH)"
	touch "$(INSTALL_PATH)"
	open "$(INSTALL_PATH)"
	@echo "Installed to $(INSTALL_PATH)"

uninstall:
	-pkill -x $(APP_NAME) 2>/dev/null || true
	rm -rf "$(INSTALL_PATH)"
	@echo "Removed $(INSTALL_PATH)"

package: build
	@rm -rf dist/dmg-staging "dist/$(APP_NAME)-$(VERSION)-macos.dmg" "dist/$(APP_NAME)-$(VERSION)-macos.zip"
	@mkdir -p dist/dmg-staging
	@cp -R "$(APP_BUNDLE)" dist/dmg-staging/
	@ln -s /Applications dist/dmg-staging/Applications
	hdiutil create -volname "$(APP_NAME)" -srcfolder dist/dmg-staging -ov -format UDZO "dist/$(APP_NAME)-$(VERSION)-macos.dmg"
	@rm -rf dist/dmg-staging
	ditto -c -k --sequesterRsrc --keepParent "$(APP_BUNDLE)" "dist/$(APP_NAME)-$(VERSION)-macos.zip"
	@cd dist && shasum -a 256 "$(APP_NAME)-$(VERSION)-macos.dmg" "$(APP_NAME)-$(VERSION)-macos.zip" > SHA256SUMS.txt
	@echo "Packaged dist/$(APP_NAME)-$(VERSION)-macos.dmg and .zip"

clean:
	rm -rf .build dist
