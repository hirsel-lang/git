# Measuring the client

The [runner](runner/main.hirsel) compares release executables on the same inputs.
The [fixture](main.hirsel) supplies the [catalogue](suites.hirsel), deterministic
history, transactions and independent checks. Only the runner launches processes.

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

Use stock Git 2.53.0. Build from the commit you will report. Set `HIRSEL_SHA`
to the full revision of the compiler used to build the binaries.

```sh
make install HIRSEL=/path/to/hirsel
make benchmark HIRSEL=/path/to/hirsel
target/git-bench target/git-fixture target/hirsel-git/hirsel-git git \
    --source "$(git rev-parse HEAD)" --hirsel-sha "$HIRSEL_SHA" \
    --rounds 2 start git/pack/make fetch/library > receipt.json
```

The runner uses host commands, reads executable files to identify them and works
in a new directory below the current directory. Use regular files for the binaries.
On platforms without a built-in approval, inspect the build policy and pass the
reported digest to make as `BENCH_APPROVE`. The client has its own approval.
The fixture keeps its original grants.

Omit the row names to run the full catalogue. The optional `git/` prefix has no
effect. `--rounds` overrides `ROUNDS` and the default of seven pairs. Use a
quiet host and pin the runner to free cores when comparing results.

Each row starts with one checked client warmup. Stock goes first in the first
pair. The order reverses in each following pair. Each side gets the same
untimed reset, including an initial fetch for the up-to-date case. The clock
covers process launch, piped input and output, and exit. It excludes setup,
answer checks and report construction. Output is bounded at 256 MiB for stdout
and 4 MiB for stderr. Truncation fails the row.

Every exit and canonical answer must agree through the last pair. The runner
checks resulting refs after updates and fetches, verifies connectivity after
fetches, and compares the full index after indexing. For `pack/make`, stock Git
indexes each result and lists its objects. The sorted IDs must match the complete
input, including multiplicity. Different delta choices can give different pack
sizes. The fixture checks the loose-object streams by contents and digest, and
walks the graph independently for the reachability rows. The library consumes
the same protocol v2 reply each time. Its count and root must match Git and
its pack checksum must match the independently decoded and hashed sideband.

## JSON receipt

Standard output is one `git-bench/v1` document. Diagnostics go to stderr.
Setup failures exit nonzero. A failed measurement also exits nonzero and keeps
the completed observations and an explanation in the receipt.

* `rows` contains only complete, checked results. Times are milliseconds.
  `hirsel_num` and `peer_num` are medians. `paired_ratio` gives the median,
  minimum and maximum of the individual client/stock ratios in `ratios`.
  Below one is faster for the client. A range crossing one is inconclusive.
* `samples` records execution order, raw monotonic nanoseconds, wall start,
  exit, stdout length, canonical answer digest, parity, host, versions,
  source and compiler revisions, executable and fixture digests, and pair
  ratio. Round zero is the warmup and never contributes to a score.
  `pack/make` also records `pack_bytes` and `object_set_parity`.
* `omissions` explains absent comparisons and rejected rows. `fetch/library`
  reports only a library time, with null peer and ratio. A filtered run is
  always unqualified. A full run also needs complete results and a measured
  one-minute load below 0.25 to qualify. The runner writes no scoreboard files.
