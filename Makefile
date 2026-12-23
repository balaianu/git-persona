PREFIX ?= $(HOME)/.local
BINDIR ?= $(PREFIX)/bin
SCRIPT = src/git-persona
TARGET = $(BINDIR)/git-persona

.PHONY: install update uninstall test clean

install: $(BINDIR)
	@echo "Installing git-persona to $(TARGET)..."
	@cp $(SCRIPT) $(TARGET)
	@chmod +x $(TARGET)
	@echo "Done. Make sure $(BINDIR) is in your PATH."
	@command -v git-persona >/dev/null 2>&1 && echo "Verified: $$(git-persona version)" || echo "Note: $(BINDIR) is not in your PATH. Add it with: export PATH=\"$(BINDIR):$$PATH\""

update: $(BINDIR)
	@echo "Updating git-persona at $(TARGET)..."
	@cp $(SCRIPT) $(TARGET)
	@chmod +x $(TARGET)
	@if command -v git-persona >/dev/null 2>&1; then \
		echo "Done. Updated to: $$(git-persona version)"; \
	else \
		echo "Done. Updated $(TARGET) — note: 'git-persona' is not on your PATH."; \
	fi

uninstall:
	@echo "Removing the git-persona binary from $(TARGET)..."
	@echo "Run 'git persona uninstall' FIRST if you want the folder rules and"
	@echo "profiles removed too — doing it after this step needs a fresh copy."
	@rm -f $(TARGET)
	@echo "Done. Rules and profiles are untouched: without 'git persona uninstall'"
	@echo "they keep applying, and the included files silently go missing."

$(BINDIR):
	@mkdir -p $(BINDIR)

test:
	@echo "Running test suite..."
	@bash tests/test_basic.sh
	@bash tests/test_prod.sh

clean:
	@echo "Nothing to clean."
