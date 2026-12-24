# The comparisons need Git 2.53.0 exactly: other versions word and decide some things differently.
# Outside CI, an installed 2.53.0 is used as it is. The macOS build has PCRE2 and Git's own regular
# expressions instead of the system's, as the Linux packages do.
# The wrapper needs bash: dash drops environment variables with names such as a.b-c.
# It keeps a GIT_EXEC_PATH that is set, as an installed Git does.
STOCK_READY := yes
STOCK_VERSION := 2.53.0
STOCK := $(CURDIR)/target/stock-git-$(STOCK_VERSION)
export STOCK STOCK_VERSION
export PATH := $(STOCK)/bin:$(PATH)

.PHONY: stock-git
stock-git:
	@set -eu; \
	if test -z "$${GITHUB_ACTIONS-}" && test "$$(git --version)" = "git version $$STOCK_VERSION"; then exit 0; fi; \
	case $$(uname -s)-$$(uname -m) in \
		Linux-x86_64) digest=c8f8918f915e7e2c18c78e321dd4dd71b797efbea729bb92c56e5e4404a6cc8d; arch=amd64;; \
		Linux-aarch64) digest=967e06d01cb68da1d89be3eddc3f69dd99317829a95d4f5157342b6284821acf; arch=arm64;; \
		Darwin-arm64) digest=5818bd7d80b061bbbdfec8a433d609dc8818a05991f731ffc4a561e2ca18c653; arch=;; \
		*) echo "No pinned Git $$STOCK_VERSION for $$(uname -sm)" >&2; exit 1;; \
	esac; \
	if test -n "$$arch"; then \
		package=git_$$STOCK_VERSION-1ubuntu1.2_$$arch.deb; \
		urls="https://launchpad.net/ubuntu/+archive/primary/+files/$$package https://snapshot.ubuntu.com/ubuntu/20261222T000000Z/pool/main/g/git/$$package"; \
	else \
		urls=https://www.kernel.org/pub/software/scm/git/git-$$STOCK_VERSION.tar.xz; \
		pcre=https://github.com/PCRE2Project/pcre2/releases/download/pcre2-10.46/pcre2-10.46.tar.bz2; \
		pcre_digest=15fbc5aba6beee0b17aecb04602ae39432393aba1ebd8e39b7cabf7db883299f; \
	fi; \
	sum() { if command -v sha256sum >/dev/null; then sha256sum; else shasum -a 256; fi <"$$1" | cut -d' ' -f1; }; \
	if test "$$(cat "$$STOCK/digest" 2>/dev/null)" != "$$digest"; then \
		mkdir -p "$$STOCK/bin" "$$STOCK/source"; \
		got=; \
		for url in $$urls; do \
			curl -fsSL --retry 3 --max-time 120 "$$url" -o "$$STOCK/archive" || continue; \
			got=$$(sum "$$STOCK/archive"); \
			if test "$$got" = "$$digest"; then break; fi; \
			echo "$$url has digest $$got, not $$digest" >&2; \
		done; \
		test "$$got" = "$$digest" || { echo "Cannot get the pinned Git $$STOCK_VERSION" >&2; exit 1; }; \
		if test -n "$$arch"; then \
			dpkg-deb -x "$$STOCK/archive" "$$STOCK"; \
		else \
			tar -xJf "$$STOCK/archive" -C "$$STOCK/source" --strip-components 1; \
			curl -fsSL --retry 3 --max-time 120 "$$pcre" -o "$$STOCK/pcre"; \
			test "$$(sum "$$STOCK/pcre")" = "$$pcre_digest" || { echo "Cannot get the pinned PCRE2" >&2; exit 1; }; \
			mkdir -p "$$STOCK/pcre-source"; \
			tar -xjf "$$STOCK/pcre" -C "$$STOCK/pcre-source" --strip-components 1; \
			(unset MAKEFLAGS MFLAGS MAKELEVEL; cd "$$STOCK/pcre-source" && \
				./configure --prefix="$$STOCK/usr" --disable-shared --enable-jit && make -j 4 install) >"$$STOCK/log" 2>&1 || \
				{ tail -n 40 "$$STOCK/log" >&2; exit 1; }; \
			env -u MAKEFLAGS -u MFLAGS -u MAKELEVEL make -C "$$STOCK/source" -j 4 prefix="$$STOCK/usr" gitexecdir=lib/git-core \
				USE_LIBPCRE=1 LIBPCREDIR="$$STOCK/usr" NO_REGEX=1 NO_GETTEXT=1 NO_TCLTK=1 PERL_PATH=/usr/bin/perl NO_PYTHON=1 NO_EXPAT=1 NO_OPENSSL=1 install >"$$STOCK/log" 2>&1 || \
				{ tail -n 40 "$$STOCK/log" >&2; exit 1; }; \
		fi; \
		printf '#!/bin/bash\ncase "$$*" in *init.templateDir=*) ;; *) export GIT_TEMPLATE_DIR="$${GIT_TEMPLATE_DIR-%s}";; esac\nGIT_EXEC_PATH="$${GIT_EXEC_PATH:-%s}" exec "%s" "$$@"\n' \
			"$$STOCK/usr/share/git-core/templates" "$$STOCK/usr/lib/git-core" "$$STOCK/usr/bin/git" >"$$STOCK/bin/git"; \
		chmod +x "$$STOCK/bin/git"; \
		echo "$$digest" >"$$STOCK/digest"; \
	fi; \
	found=$$(git --version); \
	test "$$found" = "git version $$STOCK_VERSION" || { echo "The comparisons need Git $$STOCK_VERSION, not '$$found'" >&2; exit 1; }; \
	echo "Comparing with $$found (sha256 $$digest)"
