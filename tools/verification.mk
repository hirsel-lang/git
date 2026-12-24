.PHONY: verification
verification:
	@set -eu; \
	(cd tools && "$$HIRSEL" test wording --all --frozen -j 2 --test-timeout 300); \
	mkdir -p target; \
	work=$$(mktemp -d target/git-check.XXXXXXXX); \
	trap 'rm -rf -- "$$work"' EXIT; \
	trap 'exit 1' HUP INT TERM; \
	cp -R source_tree "$$work/source_tree"; \
	cp -R git "$$work/git"; \
	mkdir -p "$$work/cli/vendor"; cp cli/vendor/regex.hpkg cli/vendor/tz.hpkg "$$work/cli/vendor/"; \
	cp -R tools/perf/git "$$work/perf"; \
	cp tools/perf/suites/git.hirsel "$$work/perf/suites.hirsel"; \
	cp -R proofs/git/replay "$$work/replay"; \
	echo 'pkg_v1.Workspace(members: ["source_tree", "git", "perf", "replay"])' > "$$work/hirsel.hdata"; \
	(cd "$$work" && \
		"$$HIRSEL" lock . && \
		"$$HIRSEL" test replay --all --frozen --grant Tasks -j 2 --test-timeout 300 && \
		"$$HIRSEL" test perf --all --frozen --grant Fs -j 2 --test-timeout 300 && \
		"$$HIRSEL" build perf --frozen --release -o git-fixture); \
	"$$work/git-fixture" catalog > "$$work/catalog"; \
	grep -Fxq 'git/fetch/library' "$$work/catalog"; \
	mv "$$work/git-fixture" target/git-fixture
