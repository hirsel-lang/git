HIRSEL ?= hirsel
DEST ?= target/hirsel-git
HTTPS_TRUST ?= System
HTTPS_PROXY_TRUST ?= System
WORKSPACE_ROOT ?=
SSH_AGENT ?=
SSH_DIR ?=
APPROVE ?=
export SSH_AGENT SSH_DIR WORKSPACE_ROOT HIRSEL DEST HTTPS_TRUST HTTPS_PROXY_TRUST APPROVE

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
	approve="$$APPROVE"; \
	if test -z "$$approve" && test "$$src" = "$$PWD"; then \
		case "$$(uname -s)-$$(uname -m)" in \
			Linux-x86_64) approve=sha256:b51f7989bdca22c9800b6eccbf7ccf0312fe0f0a28cf7a86f4ef0b65178f14f5 ;; \
			Linux-aarch64|Linux-arm64) approve=sha256:06e786909945b0d24cababdd62e2592777867172119d6c132da44b66d1191c51 ;; \
			Darwin-arm64|Darwin-aarch64) approve=sha256:524b36ebf8aef9e7e8081ff83c503e1e8b766ffc3de6057814d0822415b0167e ;; \
		esac; \
	fi; \
	if test -n "$$approve"; then \
		(cd "$$src" && "$$HIRSEL" build cli --frozen --release --grant 'Exec=host' --approve "$$approve" -o "$$work/hirsel-git"); \
	else \
		(cd "$$src" && "$$HIRSEL" build cli --frozen --release --grant 'Exec=host' -o "$$work/hirsel-git"); \
	fi; \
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
