SKILLS_DIR := $(HOME)/.claude/skills
# make install STATUSLINE=no leaves ~/.claude/settings.json alone.
STATUSLINE ?= yes

.PHONY: build install uninstall

build: build/meeting-listen build/meeting-panel

build/meeting-listen: Sources/meeting-listen.swift
	mkdir -p build
	swiftc -O -parse-as-library Sources/meeting-listen.swift -o build/meeting-listen

# The window that shows investigation results (see Sources/meeting-panel.swift). Optional: the skills do not use it.
build/meeting-panel: Sources/meeting-panel.swift
	mkdir -p build
	swiftc -O -parse-as-library Sources/meeting-panel.swift -o build/meeting-panel

# Installs the skills as personal Claude Code skills (available from any repository).
# The transcriber and its scripts live under meeting-listen; the other skills refer to them there.
install: build
	mkdir -p $(SKILLS_DIR)/meeting-listen/bin $(SKILLS_DIR)/meeting-issues $(SKILLS_DIR)/meeting-recap
	cp skills/meeting-listen/SKILL.md $(SKILLS_DIR)/meeting-listen/SKILL.md
	cp skills/meeting-listen/bin/*.sh build/meeting-listen build/meeting-panel $(SKILLS_DIR)/meeting-listen/bin/
	chmod +x $(SKILLS_DIR)/meeting-listen/bin/*
	cp skills/meeting-issues/SKILL.md $(SKILLS_DIR)/meeting-issues/SKILL.md
	cp skills/meeting-recap/SKILL.md $(SKILLS_DIR)/meeting-recap/SKILL.md
	@if [ "$(STATUSLINE)" != no ]; then python3 scripts/statusline-settings.py add || true; fi

uninstall:
	@python3 scripts/statusline-settings.py remove || true
	rm -rf $(SKILLS_DIR)/meeting-listen $(SKILLS_DIR)/meeting-issues $(SKILLS_DIR)/meeting-recap
