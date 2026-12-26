.PHONY: verification
verification:
	@set -eu; \
	"$$HIRSEL" test tools/wording --all --frozen -j 2 --test-timeout 300; \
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

BENCH_APPROVE ?= $(if $(filter Linux-x86_64,$(shell uname -s)-$(shell uname -m)),sha256:3e274b9af9f00eb0ac489672a1e799ea6ad732ca7731efe1e68b76a54049fdf1)

.PHONY: benchmark
benchmark:
	mkdir -p target
	"$(HIRSEL)" build perf --release --frozen -o target/git-fixture
	"$(HIRSEL)" build perf/runner --release --frozen --grant Exec=host -o target/git-bench $(if $(BENCH_APPROVE),--approve $(BENCH_APPROVE))
