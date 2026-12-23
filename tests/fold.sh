#!/bin/sh
# fold.sh CLIENT ARG... : run a client on an index that stock Git has just written as a sparse index
git update-index --force-write-index 2>/dev/null
exec "$@"
