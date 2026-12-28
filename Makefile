# NoxFlow Build System
# Builds noxd daemon and noxctl CLI from source.

CARGO ?= cargo
BOOTSTRAP ?= ./setup/bootstrap.sh
SCOPED_FLAGS := --noxflow-only --no-ssh-config --no-zsh-plugins --no-tmux-plugins --no-local-ai

.PHONY: all build test clippy verify install clean install-bin install-systemd install-shell

all: build

build:
	$(CARGO) build --workspace --release

test:
	$(CARGO) test --workspace

clippy:
	$(CARGO) clippy --workspace --all-targets -- -D warnings

# setup/bootstrap.sh owns every link, unit install, and rollback manifest;
# the install targets delegate to it instead of duplicating its logic.
install-bin:
	$(BOOTSTRAP) $(SCOPED_FLAGS) --install-noxflow

install-systemd:
	$(BOOTSTRAP) $(SCOPED_FLAGS)

install-shell:
	$(BOOTSTRAP) $(SCOPED_FLAGS)

install:
	$(BOOTSTRAP) $(SCOPED_FLAGS) --install-noxflow --start-noxflow

verify:
	./setup/check-shell.sh --all
	bash setup/test-installed-defaults.sh
	./setup/test-ai-config.sh
	./setup/test-bootstrap-safety.sh
	./setup/check-keybind-docs.sh
	cargo test --workspace
	@if command -v qmllint >/dev/null 2>&1; then \
		qmllint -I shell/noxflow shell/noxflow/shell.qml; \
	else \
		echo "qmllint not installed; skipping QML lint"; \
	fi

clean:
	$(CARGO) clean --workspace
