CLIENT ?= target/hirsel-git/hirsel-git
export CLIENT

.PHONY: interop exchange-interop
interop: worktree-interop hooks-interop exchange-interop program-trust thin-fetch-interop transport-interop

.PHONY: thin-fetch-interop
thin-fetch-interop: stock-git
	@set -eu; \
	client=$$(cd "$$(dirname "$$CLIENT")" && pwd)/$$(basename "$$CLIENT"); \
	temp=$$(mktemp -d); trap 'rm -rf -- "$$temp"' EXIT; \
	export GIT_CEILING_DIRECTORIES="$$temp" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null HOME="$$temp" LC_ALL=C; \
	unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES; \
	export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.directory GIT_CONFIG_VALUE_0='*'; \
	export GIT_AUTHOR_NAME=Example GIT_AUTHOR_EMAIL=author@example.org; \
	export GIT_COMMITTER_NAME=Example GIT_COMMITTER_EMAIL=author@example.org; \
	export GIT_SSH="$$temp/bridge" GIT_SSH_VARIANT=ssh; unset GIT_SSH_COMMAND; \
	printf '%s\n' '#!/bin/sh' 'exec git upload-pack "$$SOURCE"' >"$$GIT_SSH"; chmod +x "$$GIT_SSH"; \
	for format in sha1 sha256; do \
		mkdir "$$temp/$$format"; cd "$$temp/$$format"; \
		git init -q --object-format="$$format" -b main src; \
		export SOURCE=$$PWD/src; \
		git -C src config uploadpack.allowFilter true; \
		awk 'BEGIN { for (i=0;i<2000;++i) print "line",i }' >src/file; \
		git -C src add file; git -C src commit -qm base; \
		base=$$(git -C src rev-parse HEAD:file); \
		git clone -q --bare --no-local src plain; \
		git clone -q --bare --shared plain alternate; \
		git clone -q --bare --depth=1 "file://$$SOURCE" shallow; \
		git clone -q --bare --filter=blob:none "file://$$SOURCE" partial; \
		git clone -q --bare --filter=blob:none "file://$$SOURCE" missing; \
		git -C missing config --remove-section remote.origin; \
		echo addition >>src/file; git -C src commit -qam change; \
		tip=$$(git -C src rev-parse main); \
		git -C missing show-ref >refs; find missing/objects -type f | sort >files; \
		if "$$client" -C missing -c fetch.unpackLimit=1 -c protocol.version=2 fetch -q --no-tags \
			--no-auto-gc local:src refs/heads/main:refs/heads/got 2>why; then exit 1; fi; \
		grep -q "delta base $$base" why; \
		git -C missing show-ref | cmp refs -; find missing/objects -type f | sort | cmp files -; \
		for limit in 3 4; do \
			cp -R plain boundary; \
			"$$client" -C boundary -c fetch.unpackLimit=$$limit -c protocol.version=2 \
				fetch -q --no-tags --no-auto-gc local:src refs/heads/main:refs/heads/got; \
			test "$$(git -C boundary rev-parse got)" = "$$tip"; \
			git -C boundary fsck --strict --no-dangling; \
			git -C boundary count-objects -v >counts; \
			if test "$$limit" = 3; then \
				grep -qx 'count: 0' counts; grep -qx 'packs: 2' counts; \
			else \
				grep -qx 'count: 3' counts; grep -qx 'packs: 1' counts; \
				grep -qx 'prune-packable: 0' counts; \
			fi; \
			mv boundary "boundary-$$limit"; \
		done; \
		for dst in alternate partial plain shallow; do \
			case $$dst in plain|alternate) v=0;; *) v=2;; esac; \
			GIT_TRACE_PACKET="$$PWD/$$dst.trace" "$$client" -C "$$dst" -c fetch.unpackLimit=1 \
				-c protocol.version=$$v fetch -q --no-tags --no-auto-gc local:src refs/heads/main:refs/heads/got; \
			test "$$(git -C "$$dst" rev-parse got)" = "$$tip"; \
			git -C "$$dst" fsck --strict --no-dangling; \
			found=no; \
			for pack in "$$dst"/objects/pack/*.pack; do \
				git show-index --object-format="$$format" <"$${pack%.pack}.idx" >idx; \
				grep -q "$$tip" idx || continue; \
				git -C "$$dst" index-pack --strict --verify "$$PWD/$$pack"; \
				if test "$$dst" != partial; then \
					grep -q 'upload-pack< .*thin-pack' "$$dst.trace"; \
					grep -q "$$base" idx; \
				fi; \
				found=yes; \
			done; \
			test "$$found" = yes; \
			echo "$$format v$$v $$dst fetch passed"; \
		done; \
	done

.PHONY: program-trust
program-trust: stock-git
	@sh tests/program_trust.sh "$(abspath $(CLIENT))"
	@sh tests/filter_safety.sh "$(abspath $(CLIENT))"

# Stock Git sorts what `multi-pack-index verify` finds in a pack, and ties come out in another order on macOS.
exchange-interop: stock-git
	@set -eu; \
	client=$$(cd "$$(dirname "$$CLIENT")" && pwd)/$$(basename "$$CLIENT"); \
	temp=$$(mktemp -d); \
	trap 'rm -rf -- "$$temp"' EXIT; \
	export GIT_CEILING_DIRECTORIES="$$temp" GIT_CONFIG_NOSYSTEM=1 GIT_ATTR_NOSYSTEM=1 HOME="$$temp" LC_ALL=C; \
	unset GIT_CONFIG_GLOBAL GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES; \
	export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.directory GIT_CONFIG_VALUE_0="*"; \
	export GIT_AUTHOR_NAME=Example GIT_AUTHOR_EMAIL=author@example.org GIT_AUTHOR_DATE='1700000000 +0000'; \
	export GIT_COMMITTER_NAME=Example GIT_COMMITTER_EMAIL=author@example.org GIT_COMMITTER_DATE='1700000000 +0000'; \
	git --version; \
	for format in sha1 sha256; do \
		mkdir "$$temp/$$format"; cd "$$temp/$$format"; \
		"$$client" init -q --object-format="$$format" -b main native; \
		git init -q --object-format="$$format" -b main reference; \
		printf 'one\ntwo\n' >native/file; cp native/file reference/; \
		"$$client" -C native add file; "$$client" -C native commit -q -m initial; \
		git -C reference add file; git -C reference commit -q -m initial; \
		git -C native rev-parse HEAD >actual; git -C reference rev-parse HEAD >expected; cmp expected actual; \
		git -C native fsck --full --no-dangling; \
		printf 'three\n' >>reference/file; git -C reference commit -qam second; \
		git -C reference repack -adq; \
		"$$client" clone -q reference copy; cmp reference/file copy/file; \
		git -C copy fsck --full --no-dangling; \
		for args in 'rev-parse HEAD' 'cat-file -p HEAD' 'ls-tree -r -z HEAD' 'log --format=%H' 'diff HEAD^ HEAD' 'ls-files -s' 'status --porcelain'; do \
			git -C reference $$args >expected; "$$client" -C reference $$args >actual; cmp expected actual; \
		done; \
		git init -q --bare --object-format="$$format" copy/to.git; mkdir -p copy/.git/hooks; \
		printf '[safe]\n\tdirectory = *\n' >copy/trust; printf '#!/bin/sh\nexit 1\n' >copy/.git/hooks/pre-push; \
		GIT_CONFIG_GLOBAL=trust "$$client" -C copy push to.git HEAD:refs/heads/a 2>actual; \
		grep -q "^hint: .*'.git/hooks/pre-push'" actual; \
		chmod +x copy/.git/hooks/pre-push; \
		if GIT_CONFIG_GLOBAL=trust "$$client" -C copy push to.git HEAD:refs/heads/b 2>actual; then exit 1; fi; \
		test "$$(git -C copy/to.git for-each-ref --format='%(refname)')" = refs/heads/a; git -C copy/to.git fsck --full; \
		git init -q --bare -b main --object-format="$$format" a.git; \
		printf '0035git-upload-pack /a.git\000host=localhost\000\000version=2\0000014command=ls-refs\n%04xobject-format=%s\n0001000bunborn\n000csymrefs\n00000000' \
			"$$((19 + $${#format}))" "$$format" >request; \
		set -- daemon --inetd --base-path="$$PWD" --log-destination=none --verbose --informative-errors; \
		for program in git "$$client"; do \
			code=0; "$$program" "$$@" --listen=127.0.0.1 <request >actual 2>err || code=$$?; \
			test "$$code" = 128 && test ! -s actual && grep -qx 'fatal: --listen= and --port= are incompatible with --inetd' err || exit 1; \
			code=0; "$$program" "$$@" <request >actual 2>err || code=$$?; \
			test "$$code" = 255 && test ! -s err && test "$$(cat actual)" = '0027ERR repository not exported: /a.git' || exit 1; \
		done; \
		touch a.git/git-daemon-export-ok; \
		for program in git "$$client"; do \
			"$$program" "$$@" <request >actual 2>err; test ! -s err; \
			grep -qx '0000002eunborn HEAD symref-target:refs/heads/main' actual; \
			test "$$(tail -c 4 actual)" = 0000; \
		done; \
		git init -q --bare --object-format="$$format" packs.git; \
		for pack in '10000 18000 1' '17000 19000 4' '18500 20500 3' '10001 10400 2'; do \
			set -- $$pack; git init -q --bare --object-format="$$format" "from$$1.git"; \
			awk -v from="$$1" -v to="$$2" 'BEGIN { for (i = from; i < to; i++) printf "blob\ndata 5\n%d\n", i }' | \
				git -C "from$$1.git" -c fastimport.unpackLimit=1 fast-import --quiet; \
			touch -d "2020-01-01T01:01:0$$3Z" "from$$1.git"/objects/pack/*.pack; \
			mv "from$$1.git"/objects/pack/pack-* packs.git/objects/pack/; \
		done; \
		midx=packs.git/objects/pack/multi-pack-index; \
		git -c midx.version=1 -C packs.git multi-pack-index write; mv "$$midx" expected; \
		"$$client" -C packs.git multi-pack-index write; mv "$$midx" actual; cmp expected actual; \
		mv "$$(ls packs.git/objects/pack/*.pack | sed -n 2p)" aside; \
		git -c midx.version=1 -C packs.git multi-pack-index write 2>expected.err; mv "$$midx" expected; \
		"$$client" -C packs.git multi-pack-index write 2>actual.err; mv "$$midx" actual; \
		cmp expected actual; cmp expected.err actual.err; \
		"$$client" -C packs.git multi-pack-index write; mv "$$(ls packs.git/objects/pack/*.pack | sed -n 1p)" aside.1; \
		if git -C packs.git multi-pack-index verify --no-progress 2>expected; then exit 1; fi; \
		if "$$client" -C packs.git multi-pack-index verify --no-progress 2>actual; then exit 1; fi; \
		if test "$$(uname -s)" = Darwin; then sort -o expected expected; sort -o actual actual; fi; \
		cmp expected actual; \
		printf '%s interoperability passed\n' "$$format"; \
	done

.PHONY: hooks-interop
# hook_runs.sh reads what a hook was started with from /proc, which macOS does not have.
hooks-interop: stock-git $(if $(WORDING),,wording)
	@set -eu; \
	wording=$$(cd "$$(dirname "$(or $(WORDING),target/wording)")" && pwd)/wording; \
	test -f "$$CLIENT" -a -x "$$CLIENT" || { echo "No client at $$CLIENT: run make install or set CLIENT" >&2; exit 1; }; \
	client=$$(cd "$$(dirname "$$CLIENT")" && pwd)/$$(basename "$$CLIENT"); \
	export JOBS=2; \
	sh tests/hooks.sh "$$client" "$$PWD/tests/hooks.txt" sha1 & first=$$!; \
	sh tests/hooks.sh "$$client" "$$PWD/tests/hooks.txt" sha256 & second=$$!; \
	code=0; wait $$first || code=1; wait $$second || code=1; \
	test "$$(uname -s)" != Darwin || exit $$code; \
	sh tests/hook_runs.sh "$$client" "$$PWD/tests/hook_runs.txt" sha1 "$$wording" & first=$$!; \
	sh tests/hook_runs.sh "$$client" "$$PWD/tests/hook_runs.txt" sha256 "$$wording" & second=$$!; \
	wait $$first || code=1; wait $$second || code=1; exit $$code

.PHONY: narrow-refusal pack-reader native-tree native-interop pack-interop

# A client built for one folder works in it and must not touch a repository outside it.
narrow-refusal: stock-git
	@set -eu; \
	mkdir -p target; \
	work=$$(mktemp -d target/narrow.XXXXXXXX); work=$$(cd "$$work" && pwd -P); \
	trap 'rm -rf -- "$$work"' EXIT; \
	export HOME="$$work" GIT_CEILING_DIRECTORIES="$$work" GIT_CONFIG_NOSYSTEM=1; \
	unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES; \
	export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.directory GIT_CONFIG_VALUE_0="*"; \
	$(MAKE) --no-print-directory install WORKSPACE_ROOT="$$work/in" DEST="$$work/bin" </dev/null; \
	git init -q "$$work/in"; git init -q "$$work/out"; ln -s ../out "$$work/in/link"; \
	try() { \
		dir=$$1; shift; status=0; \
		(cd "$$dir" && env PWD="$$work/in" "$$work/bin/hirsel-git" "$$@") >"$$work/said" 2>&1 || status=$$?; \
		test "$$status" = 128 && grep -q '^fatal: ' "$$work/said" || { cat "$$work/said"; echo "Not refused: $$*" >&2; exit 1; }; \
	}; \
	state() { (cd "$$work/out" && find . -exec ls -ld {} + && find . -type f -exec cksum {} +) | sort | cksum; }; \
	before=$$(state); \
	mkdir "$$work/in/a"; echo one >"$$work/in/a/f"; cd "$$work/in/a"; \
	env PWD="$$work/out" "$$work/bin/hirsel-git" add f; test "$$(git ls-files --full-name)" = a/f; \
	test "$$(env -u PWD "$$work/bin/hirsel-git" rev-parse --show-prefix)" = a/; \
	test "$$("$$work/bin/hirsel-git" rev-parse --show-toplevel)" = "$$work/in"; \
	try "$$work/out" config a.b c; \
	try "$$work/in" -C "$$work/out" config a.b c; \
	try "$$work/in" -C ../out config a.b c; \
	try "$$work/in" -C link config a.b c; \
	try "$$work/in" --git-dir=../out/.git config a.b c; \
	test "$$(state)" = "$$before"; \
	echo "a narrow client works in its folder and refuses others"

# The first 320 bytes of the published SHAttered file are the collision attack. They are fetched, not kept here.
.PHONY: collision
collision:
	@set -eu; \
	mkdir -p target; \
	work=$$(mktemp -d target/collision.XXXXXXXX); \
	trap 'rm -rf -- "$$work"' EXIT; \
	url=https://shattered.io/static/shattered-1.pdf; \
	digest=2bb787a73e37352f92383abe7e2902936d1059ad9f1ba6daaa9c1e58ee6970d0; \
	curl --proto '=https' -fsSL --retry 3 --max-time 120 "$$url" -o "$$work/file" || \
		{ echo "Cannot download $$url, so SHA-1 collision detection was not tested" >&2; exit 1; }; \
	got=$$(if command -v sha256sum >/dev/null; then sha256sum; else shasum -a 256; fi <"$$work/file" | cut -d' ' -f1); \
	test "$$got" = "$$digest" || { echo "$$url has digest $$got, not $$digest" >&2; exit 1; }; \
	bytes=$$(head -c 320 "$$work/file" | od -An -v -tx1 | tr -d ' \n'); \
	cp -R source_tree "$$work/source_tree"; cp -R git "$$work/git"; \
	sed "s/@BYTES@/$$bytes/" tests/collision.hirsel >"$$work/git/collision_laws.hirsel"; \
	awk '{ print } /"wire_laws.hirsel", "wire"/ { sub("wire_laws", "collision_laws"); print }' git/hirsel.hdata >"$$work/git/hirsel.hdata"; \
	echo 'pkg_v1.Workspace(members: ["source_tree", "git"])' >"$$work/hirsel.hdata"; \
	cd "$$work"; "$$HIRSEL" lock .; \
	"$$HIRSEL" test git --all --frozen --rerun --test-timeout 300 --exact hirsel.ai/git@1/wire/git_collision_detection

pack-reader: PROGRAM := tests/pack
native-tree: PROGRAM := tools/native_tree
pack-reader native-tree:
	@set -eu; \
	mkdir -p target; out=$$PWD/target/$@; \
	work=$$(mktemp -d target/program.XXXXXXXX); \
	trap 'exit 1' HUP INT TERM; \
	trap 'rm -rf -- "$$work"' EXIT; \
	cp -R source_tree "$$work/source_tree"; cp -R git "$$work/git"; cp -R $(PROGRAM) "$$work/program"; \
	echo 'pkg_v1.Workspace(members: ["source_tree", "git", "program"])' > "$$work/hirsel.hdata"; \
	(cd "$$work" && "$$HIRSEL" lock . && "$$HIRSEL" build program --release --frozen $(if $(TRIPLE),--target $(TRIPLE)) -o "$$out")

# Native trees against stock Git's trees, comparisons and merges.
native-interop:
	@$(MAKE) --no-print-directory worktree-interop TABLES=native PART=1/1 CLIENT=target/native-tree

pack-interop: stock-git
	@set -eu; \
	reader=$$PWD/target/pack-reader; \
	temp=$$(mktemp -d); \
	trap 'rm -rf -- "$$temp"' EXIT; \
	cd "$$temp"; \
	export GIT_CEILING_DIRECTORIES="$$temp" GIT_CONFIG_NOSYSTEM=1 HOME="$$temp"; \
	unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES; \
	for format in sha1 sha256; do \
		git init -q --bare --object-format="$$format" "$$format"; \
		printf 'binary\000fixture\377\n' >expected; \
		id=$$(git -C "$$format" hash-object -w --stdin <expected); \
		echo "$$id" | git -C "$$format" pack-objects --stdout >pack; \
		printf '000dpackfile\n%04x\001' "$$(($$(wc -c <pack) + 5))" >reply; \
		cat pack >>reply; printf 0000 >>reply; \
		"$$reader" "$$id" <reply >actual; cmp expected actual; \
		printf '%s pack passed\n' "$$format"; \
	done

# Linux x86-64. Trace the receiver alone. SIGKILL precedes the named syscall.
# The client renames two files in quarantine, then three objects or pack files, then two refs.
# Stock links the same three files (a .keep goes first for packs). A stale .keep costs one retry.
# The last three exclusive opens on an uninterrupted push lock main, other and HEAD. The client opens with
# openat2, whose flags strace cannot read there; the fcntl right after an exclusive open names them.
#
# The rest is about the client's own commands. SIGKILL precedes each rename and each removal in turn,
# until a run ends without one. The locks left behind are taken away, as a user of Git has to do. Then
# the same command, its --abort or `reset --hard` must finish, with nothing lost. At the end, objects that only an old
# commit holds are pruned from a hook, just when a new commit has taken them up.
.PHONY: crash
crash: stock-git
	@set -eu; \
	client=$$(cd "$$(dirname "$$CLIENT")" && pwd)/$$(basename "$$CLIENT"); \
	temp=$$(mktemp -d); temp=$$(cd "$$temp" && pwd -P); \
	trap 'code=$$?; if test "$$code" != 0; then echo "$${point-setup}" >&2; tail -n 5 err >&2 || :; fi; rm -rf -- "$$temp"' EXIT; \
	export HOME="$$temp" LC_ALL=C GIT_CEILING_DIRECTORIES="$$temp" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$$temp/config"; \
	unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES; \
	export GIT_AUTHOR_NAME=Example GIT_AUTHOR_EMAIL=author@example.org GIT_COMMITTER_NAME=Example GIT_COMMITTER_EMAIL=author@example.org; \
	cd "$$temp"; git config --file "$$GIT_CONFIG_GLOBAL" safe.directory '*'; \
	push() { git -C src push -q "$$atomic" --receive-pack="$$1" "$$PWD/dst" main other; }; \
	published() { find "$$1/objects" -type f ! -path '*/tmp_objdir-*/*' ! -name 'tmp*' ! -name '*.keep' | wc -l; }; \
	refs() { \
		git -C dst rev-list --objects --all --no-object-names >ids; \
		git -C dst cat-file --batch-check <ids >checked; \
		if grep -q ' missing$$' checked; then exit 1; fi; \
		for branch in main other; do \
			id=$$(git -C dst rev-parse --verify "refs/heads/$$branch"); \
			case $$id in "$$old") printf O;; "$$new") printf N;; *) exit 1;; esac; \
		done; \
	}; \
	crash() { \
		point="$$format $$atomic $$layout $$server $$1"; \
		cp -a base dst; \
		if push "$$trace -e inject=$$2:signal=SIGKILL:when=$$3 $$receive" 2>err; then exit 1; fi; \
		grep -q 'killed by SIGKILL' trace; \
		test "$$(($$(published dst) - before))" -eq "$$4"; \
		refs >state; test "$$(cat state)" = "$$5"; \
		printf '%s %s' "$$1" "$$5"; \
		for f in HEAD refs/heads/main refs/heads/other; do \
			if test -f "dst/$$f.lock"; then printf ' %s' "$$f"; fi; \
		done; \
		case "$$server:$$layout:$$5:$$1" in \
			stock:packed:OO:keep) :;; \
			stock:packed:OO:*) \
				if push "$$receive" 2>err; then exit 1; fi; \
				grep -q '\.keep.*differ in contents' err; refs >state; test "$$(cat state)" = OO;; \
		esac; \
		if push "$$receive" 2>err; then printf ' retry '; else printf ' blocked '; fi; refs; echo; \
		rm -f dst/HEAD.lock dst/refs/heads/main.lock dst/refs/heads/other.lock; \
		push "$$receive"; refs >after; test "$$(cat after)" = NN; \
		git -C src push -q "$$atomic" --receive-pack="$$receive" "$$PWD/dst" follow:main follow:other; \
		git -C dst for-each-ref --format='%(objectname)' refs/heads >tips; \
		printf '%s\n%s\n' "$$follow" "$$follow" | cmp - tips; \
		git -C dst fsck --full --no-dangling; \
		rm -rf dst; \
	}; \
	for format in sha1 sha256; do \
		git init -q --object-format="$$format" -b main src; \
		echo old >src/file; git -C src add file; git -C src commit -qm old; git -C src branch other; \
		git clone -q --bare --no-local src base; git -C base config receive.autogc false; before=$$(published base); \
		echo new >src/file; git -C src commit -qam new; git -C src branch -f other; \
		old=$$(git -C src rev-parse HEAD^); new=$$(git -C src rev-parse HEAD); \
		follow=$$(git -C src commit-tree -m follow -p HEAD HEAD^{tree}); git -C src branch follow "$$follow"; \
		git -C base config core.filesRefLockTimeout 0; \
		for layout in loose packed; do \
			if test "$$layout" = loose; then limit=100; else limit=1; fi; \
			git -C base config receive.unpackLimit "$$limit"; \
			for atomic in --atomic --no-atomic; do \
				for server in stock client; do \
					if test "$$server" = stock; then receive='git receive-pack'; else export RECEIVER="$$client"; receive='"$$RECEIVER" receive-pack'; fi; \
					trace='strace -qq -o "$$HOME/trace" -e trace=openat,openat2,fcntl,rename,renameat2,link,unlink,unlinkat'; \
					cp -a base dst; push "$$trace $$receive"; rm -rf dst; \
					set -- $$(awk -v server="$$server" -v layout="$$layout" '\
						server == "stock" ? /^openat\(/ : /^openat2\(/ { op++ } \
						server == "stock" ? /^openat\(.*O_EXCL/ : /^fcntl\([0-9]+, F_SETFL, .*O_EXCL/ { \
							l1=l2; l2=l3; l3=op; \
							ln1=ln2; ln2=ln3; ln3=NR; \
						} \
						/^link\(/ { lnk++; lnk_ln[lnk]=NR; lnk_keep[lnk]=(/\.keep"/ ? 1 : 0) } \
						/^rename\(/ { rn++; rn_ln[rn]=NR } \
						/^renameat2\(/ { \
							r2++; r2_ln[r2]=NR; \
							body=$$0; sub(/^renameat2\(/, "", body); split(body, a, ","); \
							gsub(/^[[:space:]]+|[[:space:]]+$$/, "", a[1]); \
							gsub(/^[[:space:]]+|[[:space:]]+$$/, "", a[3]); \
							r2_cross[r2]=(a[1] != a[3] ? 1 : 0); \
						} \
						/^unlink\(/ { ul++; ul_ln[ul]=NR; ul_head[ul]=(/HEAD\.lock/ ? 1 : 0) } \
						/^unlinkat\(/ { ua++; ua_ln[ua]=NR } \
						END { \
							keep=0; on=0; cl=0; refn=0; rel=0; \
							if (server == "stock") { \
								for (i=1; i<=lnk; i++) { \
									if (lnk_keep[i] && keep == 0) keep=i; \
									else if (!lnk_keep[i] && lnk_ln[i] < ln1) { on++; obj[on]=i; obj_ln[on]=lnk_ln[i] } \
								} \
								for (i=1; i<=ul; i++) { \
									if (on == 3 && cl == 0 && ul_ln[i] > obj_ln[3] && ul_ln[i] < ln1) cl=i; \
									if (ul_head[i]) rel=i; \
								} \
								for (i=1; i<=rn; i++) if (rn_ln[i] > ln3) { refn++; rf[refn]=i } \
								if (layout == "packed" && keep == 0) { print "missing stock keep ordinal" > "/dev/stderr"; exit 1 } \
							} else { \
								for (i=1; i<=r2; i++) { \
									if (r2_cross[i] && r2_ln[i] < ln1) { on++; obj[on]=i; obj_ln[on]=r2_ln[i] } \
									if (r2_ln[i] > ln3) { refn++; rf[refn]=i; rf_ln[refn]=r2_ln[i] } \
								} \
								for (i=1; i<=ua; i++) { \
									if (on == 3 && cl == 0 && ua_ln[i] > obj_ln[3] && ua_ln[i] < ln1) cl=i; \
									if (refn == 2 && ua_ln[i] > rf_ln[2]) rel=i; \
								} \
							} \
							if (on != 3 || cl == 0 || l1 == 0 || l2 == 0 || l3 == 0 || refn != 2 || rel == 0) { \
								printf "incomplete ordinals for %s %s: on=%d cl=%d locks=%d,%d,%d refn=%d rel=%d\n", server, layout, on, cl, l1, l2, l3, refn, rel > "/dev/stderr"; \
								exit 1; \
							} \
							print keep, obj[1], obj[2], obj[3], cl, l1, l2, l3, rf[1], rf[2], rel; \
						}' trace); \
					test "$$#" -eq 11 || exit 1; \
					keep=$$1; obj1=$$2; obj2=$$3; obj3=$$4; cleanup=$$5; lock1=$$6; lock2=$$7; head=$$8; ref1=$$9; shift 9; ref2=$$1; release=$$2; \
					if test "$$server" = stock; then \
						move=link; ref=rename; open=openat; unlock=unlink; \
						if test "$$layout" = packed; then crash keep link "$$keep" 0 OO >keep; fi; \
					else \
						move=renameat2; ref=renameat2; open=openat2; unlock=unlinkat; \
					fi; \
					{ \
						crash object1 $$move "$$obj1" 0 OO; crash object2 $$move "$$obj2" 1 OO; \
						crash object3 $$move "$$obj3" 2 OO; crash cleanup $$unlock "$$cleanup" 3 OO; \
						crash lock1 $$open "$$lock1" 3 OO; crash lock2 $$open "$$lock2" 3 OO; crash head $$open "$$head" 3 OO; \
						crash ref1 $$ref "$$ref1" 3 OO; crash ref2 $$ref "$$ref2" 3 NO; crash release $$unlock "$$release" 3 NN; \
					} >"$$server"; \
				done; \
				diff -u stock client; cat client; \
				printf '%s %s %s publication verified\n' "$$format" "$$layout" "$$atomic"; \
			done; \
		done; \
		rm -rf src base; \
	done; \
	export client; mkdir own; cd own; mkdir locks; at=0; \
	remote_law() { \
		if git -C "$$work" config remote.origin.url >out; then "$$client" -C "$$work" remote remove origin; fi; \
		test -z "$$(git -C "$$work" for-each-ref refs/remotes)"; \
	}; \
	merge_law() { \
		if test -f "$$work/.git/MERGE_HEAD"; then "$$client" -C "$$work" merge --abort >out 2>&1; \
		elif test "$$(git -C "$$work" log -1 --format=%s)" = three && git -C "$$work" rev-parse -q --verify MERGE_AUTOSTASH >out; then \
			"$$client" -C "$$work" reset -q --hard 2>out; \
		fi; \
		if ! grep -q edited "$$work/file"; then git -C "$$work" stash show -p | grep -q edited; fi; \
	}; \
	revert_law() { \
		if test -d "$$work/.git/sequencer"; then "$$client" -C "$$work" revert --abort; git -C "$$work" diff --exit-code HEAD; fi; \
	}; \
	halt() { \
		base=$$1; law=$$2; first=$$at; shift 2; \
		for call in renameat2 unlinkat; do \
			n=0; \
			while \
				n=$$((n + 1)); at=$$((at + 1)); work=work.$$at; point="$$refs $$* $$call $$n"; cp -a "$$base" "$$work"; \
				strace -f -qq -o trace -e trace="$$call" -e inject="$$call:signal=SIGKILL:when=$$n" "$$client" -C "$$work" "$$@" >out 2>&1 || :; \
				grep -q 'killed by SIGKILL' trace; \
			do \
				find "$$work/.git" -name '*.lock' -exec mv --backup=numbered -t locks {} +; \
				"$$law"; git -C "$$work" fsck --no-dangling 2>err; \
			done; \
			printf '%s %s killed before %s calls of %s\n' "$$refs" "$$1" "$$((n - 1))" "$$call"; \
		done; \
		test "$$((at - first))" -gt 2; \
	}; \
	for refs in files reftable; do \
		src=src.$$refs; git init -q --ref-format="$$refs" -b main "$$src"; \
		for text in one two three; do echo "$$text" >"$$src/file"; git -C "$$src" add file; git -C "$$src" commit -qm "$$text"; done; \
		git -C "$$src" checkout -q -b side HEAD~2; echo side >"$$src/other"; git -C "$$src" add other; git -C "$$src" commit -qm side; \
		git -C "$$src" checkout -q main; git clone -q --ref-format="$$refs" "$$src" "clone.$$refs"; \
		halt "clone.$$refs" remote_law remote remove origin; \
		cp -a "$$src" "stopped.$$refs"; git -C "stopped.$$refs" revert --no-edit HEAD~1 HEAD >out 2>&1 || :; \
		halt "stopped.$$refs" revert_law revert --quit; \
		echo edited >>"$$src/file"; halt "$$src" merge_law merge -q --autostash side; \
	done; \
	for where in loose packed; do \
		for when in now 2.weeks.ago; do \
			point="prune $$where $$when"; work=prune.$$where.$$when; git init -q -b main "$$work"; \
			mkdir "$$work/folder"; echo one >"$$work/folder/file"; git -C "$$work" add .; git -C "$$work" commit -qm one; \
			echo two >"$$work/folder/file"; git -C "$$work" commit -qam two; \
			if test "$$where" = packed; then git -C "$$work" repack -adq; fi; \
			git -C "$$work" reset -q --hard HEAD~1; git -C "$$work" reflog expire --expire=now --all; git -C "$$work" update-ref -d ORIG_HEAD; \
			find "$$work/.git/objects" -type f -exec touch -t 202001010000 {} +; \
			if test "$$where" = packed; then set -- repack -d -q --cruft --cruft-expiration="$$when"; else set -- prune --expire="$$when"; fi; \
			printf '#!/bin/sh\n"$$client" %s\necho "[GNUPG:] SIG_CREATED " >&2\necho "-----BEGIN PGP SIGNATURE-----"\necho "-----END PGP SIGNATURE-----"\n' "$$*" >"$$work/.git/sign"; \
			chmod +x "$$work/.git/sign"; git -C "$$work" config gpg.program "$$PWD/$$work/.git/sign"; \
			echo two >"$$work/folder/file"; "$$client" -C "$$work" commit -S -qam again; \
			git -C "$$work" fsck --no-dangling; printf '%s passed\n' "$$point"; \
		done; \
	done
