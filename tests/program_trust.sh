#!/bin/sh
# Under GIT_TEST_ASSUME_DIFFERENT_OWNER=1, without a safe.directory exception the client must
# refuse repo-configured programs without launching them.
set -eu
client=$1
temp=$(mktemp -d)
temp=$(cd "$temp" && pwd -P)
trap 'rm -rf -- "$temp"' EXIT
cd "$temp"
export HOME=$temp GIT_CEILING_DIRECTORIES=$temp GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=$temp/config GIT_CONFIG_COUNT=0
unset GIT_CONFIG_PARAMETERS GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
export GIT_AUTHOR_NAME=Example GIT_AUTHOR_EMAIL=a@example.org
export GIT_COMMITTER_NAME=Example GIT_COMMITTER_EMAIL=a@example.org
export MARK=$temp/started PATH=$temp:$PATH
printf '%s\n' '#!/bin/sh' 'echo started >>"$MARK"' >git-external
chmod +x git-external
refused() {
	if GIT_TEST_ASSUME_DIFFERENT_OWNER=1 "$client" "$@" >"$temp/out" 2>"$temp/err" || test -e "$MARK"; then
		echo "expected a refusal without a launch for $*" >&2
		exit 1
	fi
	test -s "$temp/err"
	if ! grep -Eq "detected dubious ownership|cannot check who owns|not a git command|unsupported shell alias" "$temp/err"; then head -n 2 "$temp/err"; exit 1; fi
}
for format in sha1 sha256; do
	git init -q --object-format="$format" -b main "$temp/$format"
	cd "$temp/$format"
	for i in 1 2 3; do echo "$i" >f; git add f; git commit -qm "$i"; done
	# An owned repository is trusted without safe.directory.
	test "$("$client" rev-parse --git-dir)" = ".git"
	for kind in openpgp x509 ssh; do
		git config gpg.format "$kind"
		git config gpg."$kind".program git-external
		git config user.signingKey key
		refused commit -S --allow-empty -m signed
		refused tag -s -m signed signed
		git config --unset gpg."$kind".program
	done
	git config --unset user.signingKey
	git config gpg.ssh.defaultKeyCommand git-external
	refused commit -S --allow-empty -m signed
	git config --unset gpg.ssh.defaultKeyCommand
	git config --unset gpg.format
	git config gpg.program git-external
	refused commit -S --allow-empty -m signed
	printf '%s\n' "object $(git rev-parse HEAD)" 'type commit' 'tag check' 'tagger Example <a@example.org> 1700000000 +0000' '' note '-----BEGIN PGP SIGNATURE-----' '-----END PGP SIGNATURE-----' >"$temp/body"
	git update-ref refs/tags/check "$(git hash-object -t tag -w "$temp/body")"
	refused verify-tag check
	git config --unset gpg.program
	printf "f filter=untrusted\n" >.gitattributes
	git config filter.untrusted.clean git-external
	git config filter.untrusted.smudge git-external
	echo edited >f
	refused add f
	refused hash-object -w f
	test "$(GIT_TEST_ASSUME_DIFFERENT_OWNER=1 "$client" hash-object f)" = "$(git -C "$temp" hash-object --no-filters "$PWD/f")"
	test ! -e "$MARK"
	refused restore f
	refused cat-file --filters HEAD:f
	git config filter.untrusted.process git-external
	refused add f
	git config --remove-section filter.untrusted
	printf "f diff=untrusted\n" >.gitattributes
	git config diff.untrusted.textconv git-external
	refused cat-file --textconv HEAD:f
	refused grep --textconv edited
	refused diff-files -p --ext-diff --textconv
	git config diff.untrusted.command git-external
	refused diff-files -p --ext-diff --textconv
	git config --remove-section diff.untrusted
	rm .gitattributes
	git restore f
	git config alias.run-local '!git-external'
	git config alias.chain run-local
	refused run-local
	refused chain
	refused --git-dir=.git run-local
	refused -c alias.cmd='!git-external' cmd
	refused external
	git bisect start HEAD HEAD~2 >/dev/null
	refused bisect run git-external
	git bisect reset >/dev/null 2>&1
	git -c protocol.file.allow=always submodule add -q --name child "$PWD" sub
	git config submodule.child.update '!git-external'
	refused submodule foreach git-external
	refused submodule update --force
	# Trust just the parent. The populated child needs an independent check.
	refused -c safe.directory="$PWD" submodule foreach git-external
	refused -c safe.directory="$PWD" submodule update --force
	# send-email must not read or launch repo-configured mail programs without safe.directory.
	printf 'From: A <a@example.org>\nSubject: [PATCH] trust\n\nbody\n' >"$temp/p.patch"
	git config sendemail.sendmailCmd git-external
	git config sendemail.toCmd git-external
	git config sendemail.ccCmd git-external
	git config sendemail.headerCmd git-external
	GIT_TEST_ASSUME_DIFFERENT_OWNER=1 "$client" send-email --dry-run --quiet --from='A <a@example.org>' --to='b@example.org' "$temp/p.patch" >/dev/null
	test ! -e "$MARK"
	git config --remove-section sendemail
	# Positive control for all three ways to reach the marker program.
	for cmd in run-local external; do GIT_TEST_ASSUME_DIFFERENT_OWNER=1 "$client" -c safe.directory='*' "$cmd"; done
	GIT_TEST_ASSUME_DIFFERENT_OWNER=1 "$client" -c safe.directory='*' submodule --quiet foreach git-external
	GIT_TEST_ASSUME_DIFFERENT_OWNER=1 "$client" -c safe.directory='*' submodule --quiet update --force
	test "$(wc -l <"$MARK")" -eq 4
	rm "$MARK"
	echo "$format program ownership checks passed"
done
