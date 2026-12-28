HIRSEL ?= hirsel
DEST ?= target/hirsel-git
HTTPS_TRUST ?= System
HTTPS_PROXY_TRUST ?= System
WORKSPACE_ROOT ?=
SSH_AGENT ?=
SSH_DIR ?=
export SSH_AGENT SSH_DIR WORKSPACE_ROOT HIRSEL DEST HTTPS_TRUST HTTPS_PROXY_TRUST

.PHONY: install
install:
	@set -eu; \
	test ! -e "$$DEST" && test ! -L "$$DEST" || { echo "Destination already exists: $$DEST" >&2; exit 1; }; \
	"$$HIRSEL" lock . --locked; \
	mkdir -p target; \
	work=$$(mktemp -d target/build.XXXXXXXX); work=$$(cd "$$work" && pwd); \
	trap 'rm -rf -- "$$work"' EXIT; \
	trap 'exit 1' HUP INT TERM; \
	src=$$PWD; \
	if test "$$HTTPS_TRUST$$WORKSPACE_ROOT$$SSH_AGENT$$SSH_DIR" != System || test "$$HTTPS_PROXY_TRUST" != System; then \
		mkdir "$$work/src"; \
		(cd tools && "$$HIRSEL" run distribution/stage --frozen --grant Args --dir "$$src" --dir "$$work/src" --grant Stderr -- \
			git-client "$$HTTPS_TRUST" "$$WORKSPACE_ROOT" "$$SSH_AGENT" "$$SSH_DIR" "$$HTTPS_PROXY_TRUST"); \
		src=$$work/src; \
	fi; \
	(cd "$$src" && "$$HIRSEL" build cli --frozen --release --grant 'Exec=host' -o "$$work/hirsel-git"); \
	mkdir -p -- "$$(dirname -- "$$DEST")"; \
	mkdir -- "$$DEST" || { echo "Destination already exists: $$DEST" >&2; exit 1; }; \
	cp -- README.md LICENSE NOTICE "$$DEST/"; \
	mv -- "$$work/hirsel-git" "$$DEST/"; \
	printf 'Installed %s/hirsel-git\n' "$$DEST"

include tests/stock.mk
include tests/interop.mk
include tests/worktree.mk
include tests/servers.mk
include tools/verification.mk
