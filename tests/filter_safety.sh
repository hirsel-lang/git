#!/bin/sh
set -eu
client=$1
peer=$PWD/tests/filter_process.py
temp=$(mktemp -d)
temp=$(cd "$temp" && pwd -P)
trap 'rm -rf -- "$temp"' EXIT
export HOME=$temp GIT_CEILING_DIRECTORIES=$temp GIT_CONFIG_NOSYSTEM=1 GIT_ATTR_NOSYSTEM=1
unset GIT_CONFIG_GLOBAL GIT_CONFIG_PARAMETERS GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.directory GIT_CONFIG_VALUE_0='*'
export GIT_AUTHOR_NAME=Example GIT_AUTHOR_EMAIL=a@example.org
export GIT_COMMITTER_NAME=Example GIT_COMMITTER_EMAIL=a@example.org

reject() {
    if "$client" "$@" >.git/out 2>.git/err; then
        echo "accepted failed filter for $*" >&2
        exit 1
    else
        test "$?" = 128
    fi
    case "$1" in
        add) grep -q "clean filter 'check' failed" .git/err ;;
        restore) grep -q "smudge filter check failed" .git/err ;;
    esac
    cmp .git/index .git/before
    test ! -e .git/index.lock
    cmp "$path" .git/edited
}

for format in sha1 sha256; do
    git init -q --object-format="$format" -b main "$temp/$format"
    cd "$temp/$format"
    : >.gitattributes
    echo before >a
    printf 'BASE\000blob\n' >.git/base
    printf 'uncommitted edit\000bytes\n' >.git/edited
    for name in fail missing partial die late error abort empty delay-fail delay-unasked; do
        cp .git/base "$name.data"
    done
    git add .
    git commit -qm base
    for name in fail missing partial die late error abort empty delay-fail; do
        path=$name.data
        printf '%s filter=check\n' "$path" >.git/info/attributes
        case "$name" in
            fail) command=false ;;
            missing) command=git-not-a-real-converter ;;
            partial) command='printf partial; exit 9' ;;
            *) command=false; git config filter.check.process "python3 '$peer'" ;;
        esac
        git config filter.check.clean "$command"
        git config filter.check.smudge "$command"
        git config filter.check.required true
        cp .git/edited "$path"
        cp .git/index .git/before
        if test "$name" != empty; then
            if test "$name" != delay-fail; then reject add "$path"; fi
            echo valuable >a
            reject restore a "$path"
            test "$(cat a)" = valuable
        fi
        for required in false true; do
            if test "$required" = true && test "$name" != empty; then continue; fi
            git config filter.check.required "$required"
            cp .git/edited "$path"
            "$client" add "$path" 2>.git/err
            git show ":$path" >.git/stored
            case "$name" in
                empty) test ! -s .git/stored ;;
                delay-fail) tr a-z A-Z <.git/edited | cmp .git/stored - ;;
                *) cmp .git/stored .git/edited ;;
            esac
            git reset -q HEAD -- "$path"
            "$client" restore "$path" 2>.git/err
            if test "$name" = empty || test "$name" = delay-fail; then test ! -s "$path"; else cmp "$path" .git/base; fi
        done
        git config --remove-section filter.check
        cp .git/base "$path"
    done
    path=delay-unasked.data
    printf '%s filter=check\n' "$path" >.git/info/attributes
    git config filter.check.process "python3 '$peer'"
    cp .git/edited "$path"
    echo valuable >a
    cp .git/index .git/before
    if "$client" restore a "$path" 2>.git/err; then exit 1; else test "$?" = 128; fi
    grep -q 'filter returned an unexpected pathname' .git/err
    test "$(cat a)" = valuable
    cmp "$path" .git/edited
    cmp .git/index .git/before
    test ! -e .git/index.lock
    printf 'a diff=reader\n' >.git/info/attributes
    git config diff.reader.cachetextconv true
    ref=refs/notes/textconv/reader
    for cmd in 'git update-ref refs/notes/textconv/reader HEAD; cat' 'exit 1'; do
        git config diff.reader.textconv "$cmd"
        if "$client" cat-file --textconv HEAD:a >.git/out 2>.git/err; then exit 1; else test "$?" = 128; fi
        test "$(git rev-parse "$ref")" = "$(git rev-parse HEAD)"
        test ! -e ".git/$ref.lock"
    done
    git config diff.reader.textconv cat
    "$client" cat-file --textconv HEAD:a >.git/out
    test "$(cat .git/out)" = before
    test "$(git log -1 --format=%s "$ref")" = cat
    printf 'filter failure safety passed (%s)\n' "$format"
done
