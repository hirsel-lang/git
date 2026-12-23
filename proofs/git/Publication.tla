--------------------------- MODULE Publication ---------------------------
EXTENDS Naturals
CONSTANTS Fault, Hard

Writers == {"A", "B"}
Terminal == {"ack", "past", "conflict"}
Holding == {"locked", "checked", "written", "synced"}

VARIABLES pc, expected, objects, kept, lock, ref, durable, synced, crashed, lost, stale
vars == <<pc, expected, objects, kept, lock, ref, durable, synced, crashed, lost, stale>>
history == <<expected, crashed, lost>>
disk == <<objects, kept, lock, ref, durable, synced>>
Go(w, p) == pc' = [pc EXCEPT ![w] = p]

Init ==
    /\ pc = [w \in Writers |-> "new"]
    /\ expected \in {[w \in Writers |-> "base"], [w \in Writers |-> IF w = "A" THEN "old" ELSE "base"]}
    /\ objects = {"base"} /\ kept = objects /\ lock \in {{}, {"external"}}
    /\ ref = "base" /\ durable = ref /\ synced = {"base"}
    /\ crashed = FALSE /\ lost = FALSE /\ stale = FALSE

Persist(w) ==
    /\ pc[w] = "new" \/ (pc[w] = "uncertain" /\ w \notin objects)
    /\ Go(w, "ready")
    /\ objects' = IF Fault = "Objects" THEN objects ELSE objects \cup {w}
    /\ UNCHANGED <<kept, lock, ref, durable, synced, history, stale>>

Acquire(w) ==
    /\ pc[w] = "ready" \/ (pc[w] = "uncertain" /\ w \in objects)
    /\ (lock = {} \/ Fault = "Exclusive")
    /\ Go(w, "locked") /\ lock' = lock \cup {w}
    /\ UNCHANGED <<objects, kept, ref, durable, synced, history, stale>>

Check(w) ==
    /\ pc[w] = "locked"
    /\ (ref # w \/ Fault = "Blind")
    /\ IF ref = expected[w] \/ Fault = "Expected"
       THEN Go(w, "checked") /\ UNCHANGED lock
       ELSE Go(w, "conflict") /\ lock' = lock \ {w}
    /\ UNCHANGED <<objects, kept, ref, durable, synced, history, stale>>

Write(w) ==
    /\ pc[w] = "checked" /\ Go(w, "written")
    /\ UNCHANGED <<disk, history, stale>>

\* Syncing the lock file also keeps every name made before it.
SyncFile(w) ==
    /\ pc[w] = "written" /\ Go(w, "synced")
    /\ synced' = IF Hard /\ Fault # "File" THEN synced \cup {w} ELSE synced
    /\ kept' = IF Hard /\ Fault # "File" THEN objects ELSE kept
    /\ UNCHANGED <<objects, lock, ref, durable, history, stale>>

Rename(w) ==
    /\ pc[w] = "synced" /\ Go(w, "reply")
    /\ ref' = IF Fault = "Atomic" THEN "partial" ELSE w
    /\ lock' = lock \ {w} /\ stale' = (stale \/ ref # expected[w])
    /\ UNCHANGED <<objects, kept, durable, synced, history>>

Reply(w) ==
    /\ pc[w] = "reply" /\ Go(w, "ack")
    /\ UNCHANGED <<disk, history, stale>>

\* Stopping a process never unlinks a lock, even its own.
Interrupt(w) ==
    /\ ~lost /\ pc[w] \notin Terminal \cup {"new", "uncertain"}
    /\ lost' = TRUE /\ Go(w, "uncertain")
    /\ UNCHANGED <<disk, expected, crashed, stale>>

PowerLoss ==
    /\ ~crashed /\ crashed' = TRUE
    /\ \E name \in {durable, ref} :
        /\ ref' = IF name \in synced THEN name ELSE "partial"
        /\ durable' = ref'
        /\ lock' \in (SUBSET lock) \cup (IF name # ref THEN {{ref}} ELSE {})
    /\ \E some \in SUBSET (objects \ kept) : objects' = kept \cup some
    /\ kept' = objects'
    /\ pc' = [w \in Writers |-> CASE pc[w] = "ack" -> "past"
                               [] pc[w] \in {"new", "conflict"} -> pc[w]
                               [] OTHER -> "uncertain"]
    /\ UNCHANGED <<synced, expected, lost, stale>>

Reconcile(w) ==
    /\ pc[w] = "locked" /\ ref = w /\ Fault # "Blind"
    /\ Go(w, "reply") /\ lock' = lock \ {w}
    /\ UNCHANGED <<objects, kept, ref, durable, synced, history, stale>>

Next ==
    \/ PowerLoss
    \/ \E w \in Writers :
        \/ Persist(w) \/ Acquire(w) \/ Check(w) \/ Write(w) \/ SyncFile(w)
        \/ Rename(w) \/ Reply(w) \/ Interrupt(w) \/ Reconcile(w)

Spec == Init /\ [][Next]_vars
Kept == Hard \/ ~crashed
Intact == Kept => {ref, durable} \subseteq Writers \cup {"base"}
Reachable == Kept => {ref, durable} \subseteq objects
Conditional == ~stale
Acknowledged == \A w \in Writers : pc[w] = "ack" => ref = w /\ w \in objects
Reconciled == \A w \in Writers : pc[w] = "conflict" => ref # w
NoOvertake == \A w \in Writers : pc[w] \in Holding => lock = {w}

=============================================================================
