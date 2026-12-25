# Git safety checks

Run from the repository root with Lean as pinned here and TLC 1.8.0.
Set `TLC_JAR` to the path to the jar.

```sh
lean +"$(cat proofs/git/lean-toolchain)" -DwarningAsError=true proofs/git/TreeEdit.lean
lean +"$(cat proofs/git/lean-toolchain)" -DwarningAsError=true proofs/git/Delta.lean
cd proofs/git
java -cp "$TLC_JAR" tlc2.TLC -workers 2 -noGenerateSpecTE -config Publication.cfg Publication.tla
java -cp "$TLC_JAR" tlc2.TLC -workers 2 -noGenerateSpecTE -config PublicationDefault.cfg Publication.tla
```

`Git.Delta.Apply` relates the entire input to a sequence of instructions
and the emitted bytes. The two size fields each have 64 bits available.
`prefixBound` proves that every accepted prefix stays within the target,
each copy is complete, and both input consumption and output growth bound
instruction count. `applied` includes the headers and caller's cap on both base and output.
The model uses natural numbers and the same remaining-length checks as a
bounded implementation. It assumes the input and base fit in memory.

`Git.untouchedBatch` compares the whole subtree, including its mode and
ID, at any path incomparable by component prefix with every edit. Rebuilding
may prune empty directories. The ID width and parent calculation are
arbitrary. The proof assumes a validated tree and applicable edits. Neither
Lean development establishes a refinement from the executable.

## One loose proposal ref

Two writers A and B have distinct intended commits and both expect the
base, or A expects a stale ID. The initial lock is absent or foreign.
Persisting a commit covers its entire object closure. Rename replaces the
whole ref and releases the lock. The guarantee is Git's own. Folders are
never synced, so a rename may survive a power loss or disappear, even after
the reply. `Hard` says that `core.fsync` names `loose-object` and `reference`.
Then the lock file is synced before its rename, and a ref that survives is
whole and names objects that survive. This assumes a filesystem that keeps the
names made before a file sync, as journaling ones do. Without `Hard`, which is
the default, a power loss may leave the ref cut short or its objects missing.
An interrupted process never does either.
The check allows one process interruption and one power loss in either
order, including loss of a reply. A rollback can recover the lock creation without its rename.
An orphaned lock can block all progress.
A retry reacquires the lock before comparing IDs. If it sees its own
commit it releases the lock and reports success. Objects a power loss took
are written again first.
The old ID permits another attempt and a different ID means conflict.

The four initial states reach 1853 distinct states at depth 18 with `Hard` and
2179 at depth 19 without.
The model checks safety only. It excludes unrelated ref mutations,
change-away-and-back detection, object collection and multi-ref updates.
The durability assumptions require separate filesystem checks.

### Counterexamples

Substitute each `Publication<guard>Negative.cfg` in the TLC command.
Each check must exit 12 with the named invariant violation. These are
action traces from TLC. Unless specified, start unlocked with both writers
expecting base. Actions belong to A unless prefixed with B.
`stage` abbreviates Persist, Acquire, Check, Write, SyncFile in order.
A disabled operation keeps its place in the trace and omits its effect.

| Guard | Trace | Violation |
|---|---|---|
| Objects | stage, Rename | Reachable. A is visible before its objects exist. |
| Exclusive | Foreign lock present. stage, B.Persist, B.Acquire, B.Check, Rename, B.Write, B.SyncFile, B.Rename | Conditional. Both passed the check against base and B replaced A. |
| Expected | A expects old. stage, Rename | Conditional. A replaced base despite its stale expectation. |
| Atomic | stage, Rename | Intact. Readers see a partial ref. |
| File | stage, Rename, PowerLoss keeping A's name | Intact. The file contents are lost. |
| Blind | stage, Rename, PowerLoss keeping A, Acquire, Check | Reconciled. Repeating the conditional write reported a conflict with A's own commit. |

## Filesystem replay

Run the schedules on isolated `std.sim.fs` mounts with a Tasks grant.
The loose SHA-1 and SHA-256 fixtures contain a commit, tree and blob per
proposal. The laws call `git_core.repository.write` and `publish`, recording
the syncs and the rename on an uninterrupted mount: the lock file's sync comes
first when the setting asks for it, and there is no sync otherwise. They stop
fresh mounts at the rename and check the recovered ref, lock, commits, tree
entries and blob contents through the Git reader. Recovery covers retry,
conflict, orphaned locks, a rename that a power loss undid after the reply and
another power loss after `Already`. The delta laws
read both inputs from the mount and call `git_core.delta.apply`. They check every
truncation of two encodings of the same copy, the last legal source byte,
size overflow, and exact output at one instruction per byte.

```sh
make verification
```

`make verification` runs these filesystem replay laws together with the wording
and performance checks; it does not run the Lean or TLC proofs above.

The [subtree integration law](https://github.com/hirsel-lang/hirsel/tree/main/compiler/hirsel-git-workspace) exercises the separate workspace overlay package.
