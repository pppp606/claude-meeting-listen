SKILLS_DIR := $(HOME)/.claude/skills
# make install STATUSLINE=no leaves ~/.claude/settings.json alone.
STATUSLINE ?= yes

.PHONY: build install uninstall app dist

build: build/meetlint-listen build/meetlint

build/meetlint-listen: Sources/meetlint-listen.swift
	mkdir -p build
	swiftc -O -parse-as-library Sources/meetlint-listen.swift -o build/meetlint-listen

# The window that shows investigation results (see Sources/meetlint.swift). Optional: the skills do not use it.
build/meetlint: Sources/meetlint.swift scripts/info-plist.sh
	mkdir -p build
	scripts/info-plist.sh meetlint "$$(git describe --tags --always --dirty 2>/dev/null || echo dev)" build/meetlint-Info.plist
	swiftc -O -parse-as-library Sources/meetlint.swift -o build/meetlint \
	  -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker build/meetlint-Info.plist

# Installs the skills as personal Claude Code skills (available from any repository); see install.sh.
install: build
	SKILLS_DIR="$(SKILLS_DIR)" STATUSLINE="$(STATUSLINE)" ./install.sh

# build/Meetlint.app, signed ad hoc, to try the app out: open build/Meetlint.app (see scripts/app.sh).
app:
	scripts/app.sh build "$$(git describe --tags --always --dirty 2>/dev/null || echo dev)"
	codesign --force --sign - --identifier "$$(scripts/bundle-id.sh meetlint-listen)" build/Meetlint.app/Contents/MacOS/meetlint-listen
	codesign --force --sign - build/Meetlint.app
	@# The app is made anew at the same path: have Finder and Launch Services look at it again, or they keep the old icon.
	touch build/Meetlint.app
	/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f build/Meetlint.app

# A release to hand out: dist/Meetlint.dmg for Apple silicon, signed and notarized when it can be (see scripts/dist.sh).
dist:
	scripts/dist.sh

uninstall:
	@python3 scripts/statusline-settings.py remove || true
	rm -rf "$(SKILLS_DIR)/meetlint-listen" "$(SKILLS_DIR)/meetlint-issues" "$(SKILLS_DIR)/meetlint-recap"
