# Measuring the client

The [runner](runner/main.hirsel) compares release executables on the same inputs.
The [fixture](main.hirsel) supplies the [catalogue](suites.hirsel), deterministic
history, transactions and independent checks. Only the runner launches processes.

## Line comparison

Run `git-fixture lines-myers PASSES` or `git-fixture lines-histogram PASSES`.
Standard input is a sequence of pairs. For each pair write the old and new
byte lengths as two little-endian unsigned 64-bit integers, then the old bytes
and the new bytes. For example, to replace the last line and remove its final
newline, pipe this into either command with a pass count of 1.

```sh
printf '\004\0\0\0\0\0\0\0\003\0\0\0\0\0\0\0a\nb\na\nB'
```

The fixture passes both complete buffers to the patch writer's reusable line
comparison, with exact whitespace and no indent heuristic.
It prints the last pass only. Each change gives the zero-based old start, old
count, zero-based new start and new count, separated by spaces. A line with
just `-` ends each pair. Compare every row with the hunk headers from
`git diff --no-index --text --no-indent-heuristic -U0 --diff-algorithm=ALGORITHM`.
Subtract one from a header start only when that side has a nonzero count.
Record the Git revision. Older command-line versions can trim a common suffix
at zero context and leave shared lines inside a moved Histogram replacement.
For counters, take the difference between two pass counts on the same input
to exclude startup, reading and formatting.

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

## Real repository

`--real REPO` adds 23 workloads from a pinned, shallow bare repository. Supply
its local path. The source stays read-only. The runner verifies the snapshot
before timing and prepares five packs totalling 70,795,039 bytes. It checks
the packed object inventory, history, file lists and both endpoint trees.
The [fixture constants](runner/real.hirsel) identify the exact input.

| Input | Value |
| --- | --- |
| Tip | `71395d8cd76b20870fa096829e1499d841a4907d` |
| Shallow boundary | `653d8b7db1ec808f74d09f78b33be74c9fe2e2f9` |
| History | 64 commits and 12,534 objects |
| Tracked paths | 10,856 at the tip and 10,769 at the boundary |

| Rows under `git/real/` | Work and checks |
| --- | --- |
| `status/clean`, `status/dirty`, `status/untracked` | Read a clean checkout, then separate inputs with 64 tracked edits or 64 untracked paths. |
| `diff/worktree`, `diff/staged` | Compare the same 64 edits before and after staging. |
| `diff/commit`, `diff/rename` | Compare the two trees, checking the complete patch or 524 name-status changes including an exact rename. |
| `add` | Stage both sets of 64 changes and compare status and the index tree. |
| `checkout`, `switch` | Move to the old commit detached or on a branch. Check HEAD, branch, all paths, index tree and clean status. |
| `log/oneline`, `log/name-only`, `log/patch`, `log/pickaxe` | Print history with twelve-digit IDs, changed paths, patches, or changes in the count of a fixed string. |
| `blame`, `grep` | Attribute 2,339 lines of a repeatedly edited file or count fixed-string matches across source files. |
| `repack`, `gc`, `fsck` | Verify refs, history, complete object inventory and full integrity. Repack and GC must consolidate the five packs. |
| `merge-base` | Find the common ancestor at the shallow boundary. |
| `clone/full`, `fetch/full`, `fetch/no-op` | Use file transport and compare resulting refs and objects. Check the clone worktree and index, or the fetched head and unchanged storage for the no-op. |

## Running

Build release binaries with stock Git 2.53.0 available. Set `HIRSEL_SHA` to
the compiler revision. `--source` names the commit used for the **client**.
`--runner-sha` names the commit used for the **runner and fixture**. Keep the
latter fixed when comparing different clients. All revisions are full Git IDs.

```sh
make install HIRSEL=/path/to/hirsel
make benchmark HIRSEL=/path/to/hirsel
rev=$(git rev-parse HEAD)
target/git-bench target/git-fixture target/hirsel-git/hirsel-git git \
    --source "$rev" --runner-sha "$rev" --hirsel-sha "$HIRSEL_SHA" \
    --rounds 2 start git/pack/make fetch/library > receipt.json
```

The runner launches host commands, reads executable files to identify them
and works in a new directory below the current directory. Use regular files
for binaries. On platforms without a built-in approval, inspect the build
policy and pass the reported digest to make as `BENCH_APPROVE`. The client
has its own approval. The fixture keeps its original grants.

Omit row names to run the harbour catalogue or, with `--real`, both catalogues.
Row names accept the optional `git/` prefix. `--rounds` overrides `ROUNDS` and
the default of seven rounds. This Linux example adds a pinned gix v0.62.0
binary and a separate profiling pass. Use an available CPU on a quiet host.
On a hybrid Intel machine pick a P-core.

```sh
taskset -c "$CPU" target/git-bench target/git-fixture target/hirsel-git/hirsel-git git \
    --source "$CLIENT_SHA" --runner-sha "$rev" --hirsel-sha "$HIRSEL_SHA" \
    --real "$SNAPSHOT" --gix "$GIX" --profile --rounds 2 \
    pack/make real/status/dirty real/merge-base > profiled.json
```

## Comparisons

Each row starts with one checked client warmup. The first round runs stock,
then gix where applicable, then the client. The order reverses in each following
round. Each peer receives a fresh equivalent input, including a prefilled
destination for an up-to-date fetch. The clock covers process launch, piped
input and output, and exit. It excludes preparation, answer checks and reporting.
Capture limits are 256 MiB for stdout and 4 MiB for stderr. Truncation fails the row.

Every exit and canonical answer must agree through the last round. The runner
checks resulting refs after updates and fetches, verifies connectivity after
fetches, and compares the full index after indexing. For `pack/make`, stock Git
indexes each result and lists its objects. The sorted IDs must match the complete
input, including multiplicity. Different delta choices can give different pack
sizes. The fixture checks the loose-object streams by contents and digest, and
walks the graph independently for the reachability rows. The library consumes
the same protocol v2 reply each time. Its count and root must match Git and
its pack checksum must match the independently decoded and hashed sideband.

The [gix adapter](runner/gix.hirsel) has matching commands for `start`,
`objects/unordered`, `pack/make`, `trees/compare`, `base/all`, both harbour CLI
fetches, the three real status rows, `real/diff/rename`, `real/merge-base` and
`real/clone/full`. It validates command-specific output and resulting state
against the stock answer. For example, a successful fetch with an empty ref
set fails. Unsupported comparisons include a reason in the receipt.

## JSON receipt

Standard output is one `git-bench/v2` document for the Git coarse suite.
Diagnostics go to stderr. A failed measurement exits nonzero and keeps the
completed observations and an explanation in the receipt.

* `rows` contains only complete, checked results keyed by `workload` and
  `peer_name`. `hirsel_num` and `peer_num` are median milliseconds.
  `paired_ratio` gives the median, minimum and maximum of the individual
  client/peer ratios in `ratios`. Below one is faster for the client. A range
  crossing one is inconclusive. A gix failure leaves valid stock pairs intact.
* `samples` records order, raw monotonic nanoseconds, wall start, exit,
  stdout length, canonical answer digest, parity, host, versions, source
  revisions, executable and fixture digests, and pair ratios. Round zero
  is the warmup and never contributes to a score. A client sample shares its
  time between `pair_ratio` against Git and `gix_pair_ratio` where applicable.
* `pack_bytes` records the generated stdout pack or gix output file for
  `pack/make` and stored pack totals for fetch, clone, repack and GC.
  `pack_basis` distinguishes those cases. A no-op reports the bytes already
  stored in the destination. `object_set_parity` records full inventory checks.
* `omissions` explains absent comparisons. `fetch/library` has null peer and
  ratio. `errors` identifies failed workloads, peers, stages and reasons.
  A filtered run is unqualified. An unfiltered run requires complete wall
  results and a measured one-minute load below 0.25 to qualify.
* With `--profile`, `profiles` holds a fresh invocation per selected row, peer
  and mode after all timing. The runner repeats the same resets and compares
  each canonical answer with its wall reference. Linux tools provide user cycles
  and instructions via `perf stat`, hotspots via `perf record` and `perf report`,
  peak RSS in KiB via GNU time, and syscall counts via `strace -f -c`. Keep the
  directory named by `profile_dir` with the receipt. It contains raw results,
  diagnostics, reports and partial files. A recording with no samples is labeled
  explicitly. A profile error gives `profile_status=partial` and a nonzero exit.
  Profiles never enter wall scores.

The runner writes no scoreboard files.
