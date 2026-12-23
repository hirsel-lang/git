# Measuring the client

`measure.py` times the client against stock Git on work that people wait for,
and checks every answer. `main.hirsel` makes the input and holds the checks that
need no Git. The names of the rows are in [`../suites/git.hirsel`](../suites/git.hirsel).

These rows replaced an earlier set on 23 December 2026. They use other
histories, sizes and commands, so **numbers from before that day can't be
compared with numbers from these rows.**

## The harbour

`git-fixture graph` prints a history for `git fast-import`: 7200 trips of five
boats. All leave from the first commit. After that each boat follows its own
line, every 23rd trip merges a second boat and every 310th a third. A trip
rewrites one file. There is a branch `pier-NNNN` at every ninth trip, 800 in all,
and a tag object `trip-N` at every fortieth, 180 in all. The objects are in one
pack and the references are packed.

`git-fixture prepare` fills a second repository with 4096 loose blobs of 1 KiB.

## Rows

| Row | Why it is there |
| --- | --- |
| `git/start` | Scripts and prompts start Git over and over, so the cost of a single `rev-parse` counts. |
| `git/hash/many-small` | Tools hash whole folders through one process: 1800 notes, paths on standard input. |
| `git/hash/one-large` | One file of 36 MB shows the speed of reading and hashing alone. |
| `git/objects/metadata` | Repository tools ask for the type and size of everything; here all objects are loose. |
| `git/objects/sorted` | The same walk for IDs only shows what opening each object costs. |
| `git/objects/unordered` | A caller that needs no order should not pay for one. |
| `git/contents/history` | Search and import tools read every object of a packed history, deltas included. |
| `git/pack/make` | A push or a repack has to choose and write a pack of the whole history. |
| `git/pack/index` | Each clone and each large fetch ends with indexing a pack. |
| `git/refs/create` | Mirrors and migrations add thousands of references in one transaction: 2600 here. |
| `git/refs/move` | A mirror that catches up moves them, and each old value is checked. |
| `git/refs/delete` | Cleaning up merged branches deletes many at once. |
| `git/refs/list` | Completion, prompts and editors list references all the time. |
| `git/reach/ahead-behind` | A branch overview shows for each of 800 branches how far it is from one commit. |
| `git/reach/is-base` | Review tools ask which branch a change started from; only first parents count. |
| `git/reach/merged` | Before a clean-up people ask which branches are already in. |
| `git/reach/contains` | After a fix people ask which branches have it. |
| `git/trees/compare` | Comparing two distant releases walks two whole trees. |
| `git/trees/history` | `log --name-only` compares a tree with its parent for each commit. |
| `git/base/all` | Every merge first looks for the best common ancestors; these are the tips of two boats. |
| `git/fetch/everything` | A first fetch into an empty repository, over `file://`. |
| `git/fetch/nothing-new` | The most common fetch finds nothing, with nearly a thousand references to compare. |
| `git/fetch/library` | The library alone receives the reply of `upload-pack`, without the client around it. |

## Running

```sh
make install HIRSEL=/path/to/hirsel
make verification HIRSEL=/path/to/hirsel
python3 tools/perf/git/measure.py target/git-fixture target/hirsel-git/hirsel-git git
```

Names of rows after the three programs run only those rows. `ROUNDS` sets the
number of pairs, 7 unless given. Client and stock take turns, and each pair
swaps who goes first. The table shows the median times in milliseconds, the
median of the paired ratios, and the lowest and highest ratio. If those two lie
on either side of 1, the row decides nothing. Use a quiet machine and pin the
run to free cores, for example with `taskset`.

Each answer has to equal that of stock Git 2.53.0. Packs are compared by the
objects they hold, because two clients may choose different deltas. The `reach`
rows are also checked by `git-fixture reach`, which counts commits one by one,
and its own laws rest on a small history worked out by hand. The `objects` rows
are checked by content and digest. The library row has no stock counterpart; its
number of objects is checked.

