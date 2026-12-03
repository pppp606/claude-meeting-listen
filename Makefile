SKILLS_DIR := $(HOME)/.claude/skills

.PHONY: build install uninstall

build: build/meeting-listen

build/meeting-listen: Sources/meeting-listen.swift
	mkdir -p build
	swiftc -O -parse-as-library Sources/meeting-listen.swift -o build/meeting-listen

# Installs the skills as personal Claude Code skills (available from any repository).
# The transcriber and its scripts live under meeting-listen; the other skills refer to them there.
install: build
	mkdir -p $(SKILLS_DIR)/meeting-listen/bin $(SKILLS_DIR)/meeting-issues
	cp skills/meeting-listen/SKILL.md $(SKILLS_DIR)/meeting-listen/SKILL.md
	cp skills/meeting-listen/bin/*.sh build/meeting-listen $(SKILLS_DIR)/meeting-listen/bin/
	chmod +x $(SKILLS_DIR)/meeting-listen/bin/*
	cp skills/meeting-issues/SKILL.md $(SKILLS_DIR)/meeting-issues/SKILL.md

uninstall:
	rm -rf $(SKILLS_DIR)/meeting-listen $(SKILLS_DIR)/meeting-issues
