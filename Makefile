SKILL_DIR := $(HOME)/.claude/skills/meeting-listen

.PHONY: build install uninstall

build: build/meeting-listen

build/meeting-listen: Sources/meeting-listen.swift
	mkdir -p build
	swiftc -O -parse-as-library Sources/meeting-listen.swift -o build/meeting-listen

# Claude Code の個人用スキルとして入れる（どのリポジトリで起動した Claude Code からも使える）
install: build
	mkdir -p $(SKILL_DIR)/bin
	cp skill/SKILL.md $(SKILL_DIR)/SKILL.md
	cp skill/bin/start.sh skill/bin/follow.sh skill/bin/stop.sh build/meeting-listen $(SKILL_DIR)/bin/
	chmod +x $(SKILL_DIR)/bin/*

uninstall:
	rm -rf $(SKILL_DIR)
