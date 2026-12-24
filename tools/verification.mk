.PHONY: verification
verification:
	@set -eu; \
	(cd tools && "$$HIRSEL" test wording --all --frozen -j 2 --test-timeout 300); \
	"$$HIRSEL" lock . --locked; \
	"$$HIRSEL" test proofs/git/replay --all --frozen --grant Tasks -j 2 --test-timeout 300; \
	"$$HIRSEL" test perf --all --frozen --grant Fs -j 2 --test-timeout 300; \
	mkdir -p target; \
	work=$$(cd "$$(mktemp -d target/git-check.XXXXXXXX)" && pwd); \
	trap 'rm -rf -- "$$work"' EXIT; \
	trap 'exit 1' HUP INT TERM; \
	"$$HIRSEL" build perf --frozen --release -o "$$work/git-fixture"; \
	"$$work/git-fixture" catalog > "$$work/catalog"; \
	grep -Fxq 'git/fetch/library' "$$work/catalog"; \
	mv "$$work/git-fixture" target/git-fixture
