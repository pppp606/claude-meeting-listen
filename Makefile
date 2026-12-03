SKILLS_DIR := $(HOME)/.claude/skills

.PHONY: build install uninstall

build: build/meeting-listen

build/meeting-listen: Sources/meeting-listen.swift
	mkdir -p build
	swiftc -O -parse-as-library Sources/meeting-listen.swift -o build/meeting-listen

# Claude Code の個人用スキルとして入れる（どのリポジトリで起動した Claude Code からも使える）
# 文字起こしのツールとスクリプトは meeting-listen に置き、ほかのスキルもそこを参照する
install: build
	mkdir -p $(SKILLS_DIR)/meeting-listen/bin $(SKILLS_DIR)/meeting-issues
	cp skills/meeting-listen/SKILL.md $(SKILLS_DIR)/meeting-listen/SKILL.md
	cp skills/meeting-listen/bin/*.sh build/meeting-listen $(SKILLS_DIR)/meeting-listen/bin/
	chmod +x $(SKILLS_DIR)/meeting-listen/bin/*
	cp skills/meeting-issues/SKILL.md $(SKILLS_DIR)/meeting-issues/SKILL.md

uninstall:
	rm -rf $(SKILLS_DIR)/meeting-listen $(SKILLS_DIR)/meeting-issues
