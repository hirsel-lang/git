#!/bin/sh
# Runs each command of a table with hooks in place, by stock Git and by the client, and compares
# the exit status, both outputs, what every hook saw and the repository that is left.
# `hook_runs.sh CLIENT TABLE FORMAT WORDING` prints what differs and fails if anything does. The
# program WORDING, built from tools/wording, leaves out how advice is worded. With `git` as the
# client and SHOW=1 it prints what stock Git does.
# Stock Git hands its hooks every stream it was started with, so none but the first three may be open,
# and Hirsel preserves signals that were SIG_IGN when it started, so reset them to SIG_DFL.
if test -z "${STREAMS_CLOSED-}"; then
	STREAMS_CLOSED=yes exec bash -c '
		for stream in /proc/$$/fd/*; do
			stream=${stream##*/}
			if test "$stream" -gt 2; then eval "exec $stream>&-"; fi
		done
		exec python3 -c "import os, signal, sys
for sig in (signal.SIGHUP, signal.SIGINT, signal.SIGQUIT, signal.SIGPIPE):
    signal.signal(sig, signal.SIG_DFL)
os.execvp(\"sh\", [\"sh\"] + sys.argv[1:])" "$@"' bash "$0" "$@"
fi
set -eu
client=$1 table=$2 format=$3 wording=${4:-}
work=$(mktemp -d)
work=$(cd "$work" && pwd -P)
trap 'rm -rf -- "$work"' EXIT
export GIT_CEILING_DIRECTORIES="$work" GIT_CONFIG_NOSYSTEM=1 HOME="$work" LC_ALL=C
export GIT_AUTHOR_NAME=Example GIT_AUTHOR_EMAIL=author@example.org GIT_AUTHOR_DATE='1700000000 +0000'
export GIT_COMMITTER_NAME=Example GIT_COMMITTER_EMAIL=author@example.org GIT_COMMITTER_DATE='1700000000 +0000'
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.directory GIT_CONFIG_VALUE_0='*'
unset GIT_CONFIG_GLOBAL GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_REFLOG_ACTION GIT_EDITOR EDITOR VISUAL PAGER

mkdir -p "$work/bin" "$work/base" "$work/templates/hooks" "$work/templates/info"
# A Git that is not installed where it was built for finds its templates by this variable, which hooks see.
export GIT_TEMPLATE_DIR="$work/templates"
# `saw` records what a hook was started with.
cat >"$work/bin/saw" <<'END'
#!/bin/sh
{
	echo "== ${HOOK##*/}"
	for word in "$@"; do echo "argument $word"; done
	echo "folder ${PWD#"$CASE"}"
	env | grep '^GIT_' | grep -v -E '^GIT_(EXEC_PATH|CONFIG_(COUNT|KEY|VALUE|NOSYSTEM)|AUTHOR_|COMMITTER_)' | sort
	for lock in $(cd "$CASE/r" && find .git ../o.git -name '*.lock' 2>/dev/null | sort); do echo "lock $lock"; done
	for end in 0 1 2; do
		to=$(readlink /proc/$PPID/fd/$end)
		case $to in "${CASE%/at}"/*) to=${to#"${CASE%/at}"};; pipe:*) to=pipe;; esac
		echo "stream $end $to"
	done
	echo "others $(ls /proc/$PPID/fd | grep -v -E '^([012]|10|255)$' | wc -l)"
	echo "umask $(umask)"
	grep -E '^Sig(Blk|Ign)' "/proc/$PPID/status" | tr '\t' ' '
	echo "index $(git ls-files -s 2>&1 | cksum)"
	echo "head $(git rev-parse -q --verify HEAD)"
	test ! -f "$CASE/r/.git/COMMIT_EDITMSG" || sed 's/^/message /' "$CASE/r/.git/COMMIT_EDITMSG"
} >>"$CASE/log" 2>&1
END
chmod +x "$work/bin/saw"
export PATH="$work/bin:$PATH"
# Backgrounding `one` in `/bin/sh` sets SIGINT and SIGQUIT to SIG_IGN; restore SIG_DFL before exec.
cat >"$work/dfl" <<'END'
#!/usr/bin/env python3
import os, signal, sys
for sig in (signal.SIGHUP, signal.SIGINT, signal.SIGQUIT, signal.SIGPIPE):
    signal.signal(sig, signal.SIG_DFL)
os.execvp(sys.argv[1], sys.argv[1:])
END
chmod +x "$work/dfl"

cd "$work/base"
git init -q --bare --object-format="$format" -b main o.git
git init -q --object-format="$format" -b main r
cd r
mkdir d
echo 0 >f && echo 0 >d/f && git add . && git commit -qm 0
echo 1 >e && git add . && git commit -qm 1
git checkout -q -b side main~1 && echo s >s && git add . && git commit -qm side
git checkout -q -b clash main~1 && echo c >f && git add . && git commit -qm clash
git checkout -q main && echo m >f && git commit -qam 2
rm -rf .git/hooks ../o.git/hooks && mkdir .git/hooks ../o.git/hooks

# attempt PROGRAM DIR PREPARATION HOOKS COMMAND
attempt() {
	rm -rf "$2" && mkdir "$2" && cp -a "$work/base" "$2/at" && cd "$2/at/r"
	export CASE="$2/at"
	hook() {
		file=.git/hooks/$1
		case $1 in */*) file=$1;; esac
		{ test $# = 1 || { shift; printf '%s\n' "$@"; }; } >"$file"
		chmod +x "$file"
	}
	seen() { for name; do hook "$name" '#!/bin/sh' 'HOOK=$0 saw "$@"'; done; }
	# Which lock files exist while a hook runs. Changes of pseudo-references are left out.
	locks() {
		for name; do
			hook "$name" '#!/bin/sh' 'refs=
				case ${0##*/} in
				reference-transaction)
					refs=$(sed "s/.* //" | tr "\n" " ")
					case $1$refs in aborted*|*_HEAD\ |*AUTO_MERGE\ ) exit 0;; esac;;
				esac
				set -- "${0##*/}" $refs $(cd "$CASE" && find . -name "*.lock" | sort)
				grep -qxF "$*" "$CASE/log" 2>/dev/null || echo "$*" >>"$CASE/log"'
		done
	}
	trace() {
		for name; do
			hook "$name" '#!/bin/sh' '{
				printf "%s in %s" "${0##*/}" "${PWD#"$CASE"}"
				for word; do printf " [%s]" "$word"; done
				printf "\n"
				case ${0##*/} in
				pre-receive|post-receive) echo "options $GIT_PUSH_OPTION_COUNT ${GIT_PUSH_OPTION_0-}";;
				esac
				case ${0##*/} in
				pre-push|pre-receive|post-receive|post-rewrite|reference-transaction) cat;;
				esac
			} >>"$CASE/log"'
		done
	}

	(eval "$3") >/dev/null 2>&1 </dev/null || { echo "cannot prepare: $3" >&2; exit 1; }
	(eval "$4") || { echo "cannot write the hooks: $4" >&2; exit 1; }
	code=0
	# The client reaches what is below the folder it is started in.
	(client=$1; me() {
		test ! -f "$CASE/trust" || export GIT_CONFIG_GLOBAL=../trust
		if test "$client" = git; then "$work/dfl" git "$@"; return; fi
		(from=${PWD#"$CASE"} && cd "$CASE" && HIRSEL_GIT_ROOT=$CASE exec "$work/dfl" "$client" -C "./${from#/}" "$@")
	}; echo typed | eval "$5") >"$2/out" 2>"$2/err" || code=$?
	{
		echo "exit $code"
		# A line that starts with RS ($ ) begins a part that is compared by itself.
		printf '\036$ output of %s\n' "$5"
		sed "s,$2/,,g" "$2/out"
		printf '\036$ errors of %s\n' "$5"
		sed "s,$2/,,g" "$2/err"
		printf '\036$ hooks\n'
		test ! -f "$CASE/log" || sed -E "s,$2/,,g; s/next-index-[0-9]+/next-index-N/" "$CASE/log"
		echo "== afterwards"
		git log --all --format='%H %T %P %an %ae %s%n%b' | cat
		# Inspecting the result must not refresh the index and run post-index-change.
		git --no-optional-locks status --porcelain
		git ls-files -s
		git reflog -n 3 | cat
		printf '\036$ message of %s\n' "$5"
		# Compare the presence and position of editor advice, including the recovery command.
		case $name in
		pick-edit-hooks|revert-edit-hooks)
			sed -E '
				/^# It looks .*cherry-pick\.$/ {
					N
					s/^# It looks .*cherry-pick\.\n# If .*run$/# [check cherry-pick]/
				}
				s/^# This commit .*cherry-pick\. If .*run$/# [check cherry-pick]/
				s/^# and (try|commit) again\.$/# [retry]/
				/^# (Please enter|Edit) .*message/ {
					N
					s/^# Please enter .*Lines starting\n# with .#. .*ignored.*empty message .*commit\.$/# [strip comments and abort if empty]/
					s/^# Edit .*empty message .*commit\.\n# Lines .* .#. are left out\.$/# [strip comments and abort if empty]/
				}
				s/^/message /
			' .git/COMMIT_EDITMSG;;
		*) cat .git/COMMIT_EDITMSG 2>/dev/null || :;;
		esac
		printf '\036$ files\n'
		find .git -name '*.lock' -o -name 'next-index*' -o -name 'tmp_*' | sort
		ls .git | grep -v -E '^(branches|gitk.cache|objects)$'
		printf '\036$ text for the editor of %s\n' "$5"
		cat "$CASE/extra" 2>/dev/null || :
	} >"$2/report" 2>&1
	cd "$work"
}

one() {
	name=${1%% |*} rest=${1#* |}
	case $rest in ' | '*) rest=" :$rest";; esac
	preparation=${rest%% | *} rest=${rest#* | }
	case $rest in '| '*) rest=" $rest";; esac
	hooks=${rest%% | *} command=${rest#* | }
	test -n "${hooks# }" || hooks=:
	at=$work/case-$2
	mkdir "$at"
	attempt git "$at/git" "$preparation" "$hooks" "$command"
	if test -n "${SHOW:-}"; then echo "---- $name: $command"; cat "$at/git/report"; return; fi
	attempt "$client" "$at/new" "$preparation" "$hooks" "$command"
	cmp -s "$at/git/report" "$at/new/report" || (cd "$at" && "$wording" git/report new/report) >"$at/differ" 2>&1 || {
		echo "$name: $command"
		if test -n "${WORDING_FULL:-}" && test "${WORDING_FULL:-}" != 0; then
			cat "$at/differ"
		else
			head -n "${LINES_SHOWN:-12}" "$at/differ"
		fi
	}
	chmod -R u+rwx "$at" && rm -rf "$at"
}

count=0 jobs=0
while IFS= read -r line; do
	case $line in ''|'#'*) continue;; esac
	case $line in ${ONLY:-}*) ;; *) continue;; esac
	count=$((count + 1)) jobs=$((jobs + 1))
	one "$line" "$count" >"$work/found-$count" 2>&1 &
	if test "$jobs" = "${JOBS:-4}"; then wait; jobs=0; fi
done <"$table"
wait
at=1
while test "$at" -le "$count"; do cat "$work/found-$at"; at=$((at + 1)); done >"$work/found"
if test -s "$work/found"; then cat "$work/found"; exit 1; fi
echo "$format: hooks run as in stock Git in $count commands"
