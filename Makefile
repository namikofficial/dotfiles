# NoxFlow Build System
# Builds noxd daemon and noxctl CLI from source.

CARGO ?= cargo
BOOTSTRAP ?= ./setup/bootstrap.sh
SCOPED_FLAGS := --noxflow-only --no-ssh-config --no-zsh-plugins --no-tmux-plugins --no-local-ai

.PHONY: all build test clippy install clean install-bin install-systemd install-shell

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

clean:
	$(CARGO) clean --workspace
