SKILLS_DIR := $(HOME)/.claude/skills
# make install STATUSLINE=no leaves ~/.claude/settings.json alone.
STATUSLINE ?= yes

.PHONY: build install uninstall dist

build: build/meeting-listen build/meeting-panel

build/meeting-listen: Sources/meeting-listen.swift
	mkdir -p build
	swiftc -O -parse-as-library Sources/meeting-listen.swift -o build/meeting-listen

# The window that shows investigation results (see Sources/meeting-panel.swift). Optional: the skills do not use it.
build/meeting-panel: Sources/meeting-panel.swift scripts/info-plist.sh
	mkdir -p build
	scripts/info-plist.sh meeting-panel "$$(git describe --tags --always --dirty 2>/dev/null || echo dev)" build/meeting-panel-Info.plist
	swiftc -O -parse-as-library Sources/meeting-panel.swift -o build/meeting-panel \
	  -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker build/meeting-panel-Info.plist

# Installs the skills as personal Claude Code skills (available from any repository); see install.sh.
install: build
	SKILLS_DIR=$(SKILLS_DIR) STATUSLINE=$(STATUSLINE) ./install.sh

# A release to hand out: dist/meetlint-<version>.zip for Apple silicon, signed and notarized when it can be (see scripts/dist.sh).
dist:
	scripts/dist.sh

uninstall:
	@python3 scripts/statusline-settings.py remove || true
	rm -rf $(SKILLS_DIR)/meeting-listen $(SKILLS_DIR)/meeting-issues $(SKILLS_DIR)/meeting-recap
