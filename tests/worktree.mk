ifndef STOCK_READY
include tests/stock.mk
endif

# A row that starts with `linux: ` runs on Linux only, and the comment above it says why.
# Every row runs in a shell of its own, so a function for later rows needs a `helper: ` row.
# A row whose shell cannot find a command, read the row or use an option fails the table: it would compare
# nothing. /bin/sh is dash on Ubuntu, and the tools of macOS take fewer options: `cat -vet`, and `touch -d`
# with a time such as 2020-01-01T00:00:00.
# tests/bsd holds what a tool of macOS needs to read the rows as GNU does.
# A row goes on after a command that fails, also in a file that it reads with `.`, where dash would stop.
# Some rows use dates near today, so both programs run again if midnight passed meanwhile.
# The search for a repository crosses mounts, so that a /tmp of its own changes no message.
# At most INTEROP_JOBS cases run at once, and a failing one does not hide the others: xargs starts them,
# because the make of macOS starts no more after a failure, even with -k.
INTEROP_JOBS ?= 4
TABLES ?= expiry worktree merges strategies anywhere staging announced clean bytes names ambiguous linked entered rules attributes conversion filters drivers merge_drivers tools links flagged unchanged failed rerere folders sparse folded reform history_move fast_export fast_import notes mail series modes texts conflicts encodings grep submodules subrecurse protocols blame bisect programs signatures index stores unsound storelinks keeping packing paths sizes split intent raw rawrefs broken people exports replaced logs hunks trailers rebase_i small1 small2 small3 cased rebase_edit options patched
CASES := $(foreach table,$(TABLES),case-$(table)-sha1 case-$(table)-sha256)
# PART=2/4 runs every fourth case from the second on, so all parts together run each case once.
# The slowest table comes first, to start with the others.
PART ?= 1/1
PART_CASES := $(shell echo $(CASES) | tr ' ' '\n' | awk -v part=$(PART) 'BEGIN { split(part, p, "/") } p[1] >= 1 && p[1] <= p[2] && (NR - p[1]) % p[2] == 0')

# This program compares two outputs that differ, and leaves out how help and advice are worded.
# Set WORDING to one that is already built where there is no Hirsel.
.PHONY: wording
wording:
	@mkdir -p target; "$${HIRSEL:-hirsel}" build tools/wording --frozen --grant Args --grant Env=WORDING_FULL --dir . --grant Stdout --grant Stderr -o target/wording

.PHONY: worktree-interop $(CASES)
worktree-interop: stock-git $(if $(WORDING),,wording)
	@test -n "$(PART_CASES)" || { echo "PART=$(PART) selects no case" >&2; exit 1; }
	@python3 -c 'import os, signal, sys; [signal.signal(s, signal.SIG_DFL) for s in (signal.SIGHUP, signal.SIGINT, signal.SIGQUIT, signal.SIGPIPE)]; os.environ["SIGNALS_DEFAULT"] = "yes"; os.execvp(sys.argv[1], sys.argv[1:])' \
		sh -c 'printf "%s\n" "$$@" | xargs -n 1 -P $(INTEROP_JOBS) $(MAKE) -f $(firstword $(MAKEFILE_LIST)) --no-print-directory' sh $(PART_CASES)

$(CASES): case-%:
	@set -eu; \
	if test -z "$${SIGNALS_DEFAULT-}"; then \
		exec python3 -c 'import os, signal, sys; [signal.signal(s, signal.SIG_DFL) for s in (signal.SIGHUP, signal.SIGINT, signal.SIGQUIT, signal.SIGPIPE)]; os.environ["SIGNALS_DEFAULT"] = "yes"; os.execvp(sys.argv[1], sys.argv[1:])' \
			"$(MAKE)" -f "$(firstword $(MAKEFILE_LIST))" --no-print-directory "$@"; \
	fi; \
	case=$*; \
	test -f "$$CLIENT" -a -x "$$CLIENT" || { echo "No client at $$CLIENT: run make install or set CLIENT" >&2; exit 1; }; \
	client=$$(cd "$$(dirname "$$CLIENT")" && pwd)/$$(basename "$$CLIENT"); \
	tables=$$PWD/tests; \
	wording=$$(cd "$$(dirname "$(or $(WORDING),target/wording)")" && pwd)/wording; \
	temp=$$(mktemp -d); temp=$$(cd "$$temp" && pwd -P); \
	trap 'rm -rf -- "$$temp"' EXIT; \
	export GIT_CEILING_DIRECTORIES="$$temp" GIT_CONFIG_NOSYSTEM=1 GIT_ATTR_NOSYSTEM=1 HOME="$$temp" LC_ALL=C; \
	export GIT_DISCOVERY_ACROSS_FILESYSTEM=1; \
	unset GIT_CONFIG_GLOBAL GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES; \
	export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.directory GIT_CONFIG_VALUE_0="*"; \
	export GIT_AUTHOR_NAME=Example GIT_AUTHOR_EMAIL=author@example.org GIT_AUTHOR_DATE='1700000000 +0000'; \
	export GIT_COMMITTER_NAME=Example GIT_COMMITTER_EMAIL=author@example.org GIT_COMMITTER_DATE='1700000000 +0000'; \
	lost=': (line )?[0-9]+: .*(: (command )?not found|[Bb]ad substitution|[Ss]yntax error.*|: Illegal option .*)$$|^(touch|cat|sed|date|stat|find|xargs|head|tail|sort|ls|cut|tr|seq|od|wc|cp|ln): (illegal|invalid|unrecognized|out of range|unknown) |^sed: [0-9]+: '; \
	test "$$(uname -s)" = Linux || export PATH="$$tables/bsd:$$PATH"; \
	status() { echo $$?; }; \
	show() { "$$@" 2>&1; echo "=$$(status)"; }; \
	run() { \
		rm -rf "$$temp/$$1"; mkdir -p "$$temp/$$1"; cd "$$temp/$$1"; \
		git init -q --object-format="$$format" -b main; \
		helpers=; \
		while IFS= read -r line; do \
			case $$line in \
				''|'#'*) continue;; \
				'linux: '*) test "$$(uname -s)" = Linux || continue; line=$${line#linux: };; \
				'helper: '*) \
					body=$${line#helper: }; eval "$$body"; \
					for fn in $$(printf '%s\n' "$$body" | tr ';{}' '\n' | sed -n 's/^[[:space:]]*\([A-Za-z_][A-Za-z0-9_]*\)[[:space:]]*().*/\1/p'); do \
						case " $$helpers " in *" $$fn "*) ;; *) helpers="$$helpers $$fn";; esac; \
					done; \
					continue;; \
			esac; \
			printf '\036$$ %s\n' "$$line"; \
			if (set +e; eval "$$line") 2>"$$temp/$$1.errors" </dev/null >"$$temp/$$1.row"; then echo passed; else echo failed; fi >"$$temp/$$1.result"; \
			cat "$$temp/$$1.row" "$$temp/$$1.result"; \
			if grep -ahE "$$lost" "$$temp/$$1.errors" "$$temp/$$1.row" >"$$temp/$$1.lost"; then \
				{ printf '%s\n' "$$line" | cut -c 1-200; head -n 3 "$$temp/$$1.lost"; } >>"$$temp/$$1.missing"; \
			fi; \
			dump=; \
			case $$line in *'$$GIT'*|*'$$'{GIT}*) dump=1;; esac; \
			if test -z "$$dump"; then \
				for fn in $$helpers; do case " $$line " in *[!A-Za-z0-9_]"$$fn"[!A-Za-z0-9_]*) dump=1; break;; esac; done; \
			fi; \
			if test -n "$$dump"; then \
				git status --porcelain -uall --ignored; git ls-files -s -v; git for-each-ref; cat .git/HEAD; \
				find .git -name '*.lock' 2>/dev/null | sort; \
				find . \( -path ./.git -o -type d -name .git \) -prune -o -type d -print | sort; \
				find . \( -path ./.git -o -type d -name .git \) -prune -o -type l -print | sort | while IFS= read -r link; do \
					printf '%s -> %s\n' "$$link" "$$(readlink "$$link")"; done; \
				find . \( -path ./.git -o -type d -name .git \) -prune -o -type f -exec cksum {} + | sort; \
			fi; \
		done <"$$tables/$$table.txt" >"$$temp/$$1.out"; \
	}; \
	check() { \
		fold=; \
		if test "$$table" = folded; then \
			fold="$$tables/fold.sh "; \
			export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_1=index.sparse GIT_CONFIG_VALUE_1=true; \
		fi; \
		day=; \
		until test "$$day" = "$$(date -u +%F)"; do \
			day=$$(date -u +%F); \
			GIT="$${fold}git"; run "$$1/expected"; GIT="$${fold}$$client"; run "$$1/actual"; \
		done; \
		if cat "$$temp/$$1"/*.missing 2>/dev/null; then echo "$$format $$table: a row did not run"; exit 1; fi; \
		cd "$$temp/$$1"; \
		cmp -s expected.out actual.out || "$$wording" expected.out actual.out || exit 1; \
		printf '%s %s commands match stock Git\n' "$$format" "$$table"; \
	}; \
	table=$${case%-*}; format=$${case##*-}; \
	if case $$table in bytes|raw|rawrefs) ;; *) false;; esac && ! mkdir "$$temp/$$(printf 'd\351')" 2>/dev/null; then \
		if test "$${CI-}" = true && test "$$(uname -s)" = Linux; then \
			echo "CI Linux runner refused non-UTF-8 name for $$table" >&2; exit 1; \
		fi; \
		echo "Skipping $$table: this file system only takes UTF-8 names"; exit 0; \
	fi; \
	check "$$case"
