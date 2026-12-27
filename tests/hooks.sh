#!/bin/sh
# Compares which hooks stock Git runs for each command of hooks.txt with those the client refuses
# to go on without or starts. Compares their hints about hooks that are no
# programs too. `hooks.sh CLIENT TABLE FORMAT` prints what differs and fails if anything does.
# STARTS=no is for a client that can't start programs: it has to refuse for every hook.
set -eu
client=$1 table=$2 format=$3
names="applypatch-msg commit-msg post-applypatch post-checkout post-commit post-index-change post-merge post-receive post-rewrite post-update pre-applypatch pre-auto-gc pre-commit pre-merge-commit pre-push pre-rebase pre-receive prepare-commit-msg reference-transaction update"
work=$(mktemp -d)
work=$(cd "$work" && pwd -P)
trap 'rm -rf -- "$work"' EXIT
export GIT_CEILING_DIRECTORIES="$work" GIT_CONFIG_NOSYSTEM=1 HOME="$work" LC_ALL=C GIT_EDITOR=: GIT_SEQUENCE_EDITOR=:
export GIT_AUTHOR_NAME=Example GIT_AUTHOR_EMAIL=author@example.org GIT_AUTHOR_DATE='1700000000 +0000'
export GIT_COMMITTER_NAME=Example GIT_COMMITTER_EMAIL=author@example.org GIT_COMMITTER_DATE='1700000000 +0000'
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.directory GIT_CONFIG_VALUE_0='*'
unset GIT_CONFIG_GLOBAL GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_REFLOG_ACTION

mkdir "$work/base"
cd "$work/base"
git init -q --bare --object-format="$format" -b main o.git
git init -q --object-format="$format" -b main r
cd r
mkdir d
echo 0 >f && echo 0 >d/f && git add . && git commit -qm 0
echo 1 >e && git add . && git commit -qm 1
git checkout -q -b side main~1 && echo s >s && git add . && git commit -qm side
git checkout -q -b clash main~1 && echo c >f && git add . && git commit -qm clash
git checkout -q -b up main && echo a >a && git add . && git commit -qm a && echo b >a && git commit -qam b
git checkout -q main && echo m >f && git commit -qam 2
git checkout -q up && git rebase -q main && git checkout -q main
git format-patch -q --stdout side~1..side >../side.patch
git format-patch -q --stdout clash~1..clash >../clash.patch
git remote add o ../o.git && git push -q o main && git fetch -q o
rm -rf .git/hooks ../o.git/hooks
printf '[safe]\ndirectory = *\n' >../trust
cd "$work"

# attempt PROGRAM DIR HOOKS PREPARATION COMMAND runs one case with only these hooks.
attempt() {
	rm -rf "$2" && cp -a base "$2" && cd "$2/r"
	(eval "$4") >/dev/null 2>&1 </dev/null || { echo "cannot prepare: $4" >&2; exit 1; }
	rm -f "$2/log" && mkdir -p .git/hooks ../o.git/hooks "$2/home"
	for hook in $3; do
		case $hook in
		o:*) file=../o.git/hooks/${hook#o:};;
		g:*) file=$2/home/${hook#g:};;
		*) file=.git/hooks/$hook;;
		esac
		printf '#!/bin/sh\necho %s >>"%s"\n' "$hook" "$2/log" >"$file"
		chmod "$mode" "$file"
	done
	case $5 in clone*|init*|*' clone '*) export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_1=core.hooksPath GIT_CONFIG_VALUE_1=../home;; esac
	code=0
	cd "$2"
	# A repository that is pushed to trusts only what a settings file says.
	(test "$1" = git || export GIT_CONFIG_GLOBAL=../trust; eval "\"\$1\" -c safe.directory='*' -C r $5") >"$2/out" 2>"$2/err" </dev/null || code=$?
	cd "$work"
}

one() {
	line=$1 at=$work/case-$2
	name=${line%% |*} rest=${line#* | } also=
	case $name in *' +'*) also=$(echo "${name#* }" | tr -d +) name=${name%% *};; esac
	command=${rest##*| } preparation=${rest%|*}
	preparation=${preparation% } 
	test -n "$preparation" || preparation=:
	every=
	case $command in
	clone*|init*|*' clone '*) for hook in $names; do every="$every g:$hook"; done;;
	*) for hook in $names; do every="$every $hook o:$hook"; done;;
	esac
	mode=+x
	attempt git "$at" "$every" "$preparation" "$command"
	wanted=$code runs=" $(sort -u "$at/log" 2>/dev/null | tr '\n' ' ')$also " others=
	for hook in $every; do
		case $runs in *" $hook "*) ;; *) others="$others $hook";; esac
	done
	attempt "$client" "$at" "$others" "$preparation" "$command"
	test "$code" = "$wanted" || {
		echo "$name: exit $code instead of $wanted with only the hooks Git does not run: $(head -n 2 "$at/err" | tr '\n' ' ')"
	}
	started=
	if test "${STARTS:-yes}" = yes; then
		started=" applypatch-msg commit-msg post-applypatch post-checkout post-commit post-index-change post-merge post-rewrite pre-applypatch pre-auto-gc pre-commit pre-merge-commit pre-push pre-rebase prepare-commit-msg reference-transaction o:pre-receive o:update o:post-receive o:post-update o:reference-transaction "
		case $name in
		clone|clone-bare|init) started="$started g:post-checkout g:reference-transaction g:post-index-change ";;
		esac
	fi
	for hook in $runs; do
		attempt "$client" "$at" "$hook" "$preparation" "$command"
		case $started in *" $hook "*)
			case " $also " in *" $hook "*)
				if test "$code" != "$wanted" || grep -qx "$hook" "$at/log" 2>/dev/null; then
					echo "$name: exit $code with unexpected hook $hook"
				fi
				continue;;
			esac
			if test "$code" != "$wanted" || ! grep -qx "$hook" "$at/log" 2>/dev/null; then
				echo "$name: exit $code without starting ${hook}: $(head -n 2 "$at/err" | tr '\n' ' ')"
			fi
			continue;;
		esac
		if test "$code" = 0 || ! grep -q "running the hook '.*/${hook#*:}'" "$at/err"; then
			echo "$name: exit $code without naming ${hook}: $(head -n 2 "$at/err" | tr '\n' ' ')"
		fi
	done
	mode=-x
	attempt git "$at" "$every" "$preparation" "$command"
	hints "$at/err" >"$at.hints"
	attempt "$client" "$at" "$every" "$preparation" "$command"
	for hook in $also; do
		grep -v "hooks/$hook'" "$at/err" >"$at/kept" || :
		mv "$at/kept" "$at/err"
	done
	hints "$at/err" | diff "$at.hints" - >"$at.differ" || echo "$name: other hints: $(grep '^[<>]' "$at.differ" | cut -c 1-60 | tr '\n' ' ')"
	rm -rf "$at" "$at.hints" "$at.differ"
}

hints() {
	# Which hooks the hints name. Their wording is our own, and some programs of Git name the whole path.
	sed -n "s,^hint: [^']*'\([^']*hooks/[^']*\)'.*,\1,p" "$1" | sed "s,^$at/r/,," | sort -u
}

count=0 jobs=0
while IFS= read -r line; do
	case $line in ''|'#'*) continue;; esac
	count=$((count + 1)) jobs=$((jobs + 1))
	one "$line" "$count" >"$work/found-$count" 2>&1 &
	if test "$jobs" = "${JOBS:-4}"; then wait; jobs=0; fi
done <"$table"
wait
cat "$work"/found-* >"$work/found"
if test -s "$work/found"; then cat "$work/found"; exit 1; fi
echo "$format: the hooks of $count commands match stock Git"
