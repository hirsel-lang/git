HIRSEL ?= hirsel
DEST ?= target/hirsel-git
HTTPS_TRUST ?= System
WORKSPACE_ROOT ?=
SSH_AGENT ?=
SSH_DIR ?=
export SSH_AGENT SSH_DIR WORKSPACE_ROOT HIRSEL DEST HTTPS_TRUST

.PHONY: install
install:
	@set -eu; \
	test ! -e "$$DEST" && test ! -L "$$DEST" || { echo "Destination already exists: $$DEST" >&2; exit 1; }; \
	"$$HIRSEL" lock . --locked; \
	mkdir -p tools/target; \
	work=$$(mktemp -d tools/target/git-build.XXXXXXXX); \
	trap 'rm -rf -- "$$work"' EXIT; \
	mkdir "$$work/bin"; \
	if test "$$HTTPS_TRUST$$WORKSPACE_ROOT$$SSH_AGENT$$SSH_DIR" != System; then \
		mkdir "$$work/src"; \
		root=$$PWD; (cd tools && "$$HIRSEL" build distribution/stage --frozen --grant Args --dir "$$root" --dir "$$root/$$work/src" --grant Stderr -o "$${work#tools/}/stage"); \
		"$$work/stage" git-client "$$HTTPS_TRUST" "$$WORKSPACE_ROOT" "$$SSH_AGENT" "$$SSH_DIR"; \
		(cd "$$work/src" && "$$HIRSEL" lock . --offline && "$$HIRSEL" build cli --frozen --release --grant 'Exec=host' -o hirsel-git); \
		mv "$$work/src/hirsel-git" "$$work/bin/"; \
	else \
		"$$HIRSEL" build cli --frozen --release --grant 'Exec=host' -o "$$work/bin/hirsel-git"; \
	fi; \
	cp README.md LICENSE NOTICE "$$work/bin/"; \
	mkdir -p -- "$$(dirname -- "$$DEST")"; \
	mkdir -- "$$DEST" || { echo "Destination already exists: $$DEST" >&2; exit 1; }; \
	mv -- "$$work/bin/README.md" "$$work/bin/LICENSE" "$$work/bin/NOTICE" "$$work/bin/hirsel-git" "$$DEST/"; \
	printf 'Installed %s/hirsel-git\n' "$$DEST"

include tests/stock.mk
include tests/interop.mk
include tests/worktree.mk
include tests/servers.mk
include tools/verification.mk
