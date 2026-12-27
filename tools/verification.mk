.PHONY: verification
verification:
	@set -eu; \
	"$$HIRSEL" test tools/wording --all --frozen -j 2 --test-timeout 300; \
	"$$HIRSEL" lock . --locked; \
	"$$HIRSEL" test proofs/git/replay --all --frozen --grant Tasks -j 2 --test-timeout 300; \
	"$$HIRSEL" test perf --all --frozen --grant Fs -j 2 --test-timeout 300; \
	mkdir -p target; \
	work=$$(mktemp -d target/git-check.XXXXXXXX); work=$$(cd "$$work" && pwd); \
	trap 'rm -rf -- "$$work"' EXIT; \
	trap 'exit 1' HUP INT TERM; \
	"$$HIRSEL" build perf --frozen --release -o "$$work/git-fixture"; \
	"$$work/git-fixture" catalog > "$$work/catalog"; \
	grep -Fxq 'git/fetch/library' "$$work/catalog"; \
	mv "$$work/git-fixture" target/git-fixture

BENCH_APPROVE ?= $(if $(filter Linux-x86_64,$(shell uname -s)-$(shell uname -m)),sha256:cb8a1f1eade257bac6127bacdb719848fd11089a4986177b7e3101155777c36c)

.PHONY: benchmark
benchmark:
	mkdir -p target
	"$(HIRSEL)" build perf --release --frozen -o target/git-fixture
	"$(HIRSEL)" build perf/runner --release --frozen --grant Exec=host -o target/git-bench $(if $(BENCH_APPROVE),--approve $(BENCH_APPROVE))
