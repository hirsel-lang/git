#!/usr/bin/env python3
"""Measures the rows of the catalogue: a client against stock Git, in turns, with checked answers.

measure.py FIXTURE CLIENT STOCK [ROW...]    ROUNDS=7 sets the number of pairs
"""
import hashlib
import os
import shutil
import statistics
import subprocess
import sys
import tempfile
import time

FIXTURE, CLIENT, STOCK = (os.path.abspath(shutil.which(p) or p) for p in sys.argv[1:4])
ROUNDS = int(os.environ.get("ROUNDS", "7"))
LAST = 7200
WHO = {"NAME": "Mira Holt", "EMAIL": "mira@quay.example", "DATE": "1650000000 +0000"}


def run(argv, cwd, data=None, **env):
    done = subprocess.run(argv, cwd=cwd, input=data, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env={**ENV, **env})
    if done.returncode:
        sys.exit(f"{argv}: exit {done.returncode}: {done.stderr.decode(errors='replace')[:400]}")
    return done.stdout


def fixture(*words, cwd=".", data=None):
    return run([FIXTURE, *words], cwd, data)


class Lab:
    def __init__(self, top):
        self.top = top
        self.harbour, self.crates, self.files = (os.path.join(top, n) for n in ("harbour", "crates", "files"))
        run([STOCK, "init", "-q", "--bare", self.harbour], top)
        run([STOCK, "fast-import", "--quiet"], self.harbour, fixture("graph"))
        run([STOCK, "repack", "-adq"], self.harbour)
        run([STOCK, "pack-refs", "--all"], self.harbour)
        run([STOCK, "init", "-q", "--bare", self.crates], top)
        fixture("prepare", cwd=self.crates)
        os.mkdir(self.files)
        names = []
        for i in range(1800):
            names.append(os.path.join(self.files, f"note-{i}"))
            with open(names[-1], "w") as f:
                f.write(f"note {i}\n" * (1 + i * 7 % 160))
        self.names = "".join(n + "\n" for n in names).encode()
        self.large = os.path.join(self.files, "large")
        with open(self.large, "wb") as f:
            for i in range(36):
                f.write((b"%07d\n" % (i * 7919)) * 125000)
        self.pack = os.path.join(top, "all.pack")
        with open(self.pack, "wb") as f:
            f.write(run([STOCK, "pack-objects", "--all", "--stdout", "-q"], self.harbour, b""))
        self.objects = run([STOCK, "cat-file", "--batch-all-objects", "--batch-check=%(objectname)"], self.harbour)
        self.ids = b"".join(run([STOCK, "rev-list", "--topo-order", "main"], self.harbour).splitlines(True)[:2600])
        self.steps = {a: fixture("transactions", a, data=self.ids) for a in ("create", "move", "delete")}
        self.docks = os.path.join(top, "docks")
        self.quay = os.path.join(top, "quay")
        self.new_docks()

    def new_docks(self, *before):
        shutil.rmtree(self.docks, ignore_errors=True)
        run([STOCK, "init", "-q", "--bare", self.docks], self.top)
        with open(os.path.join(self.docks, "objects", "info", "alternates"), "w") as f:
            f.write(os.path.join(self.harbour, "objects") + "\n")
        for action in before:
            run([STOCK, "update-ref", "--stdin"], self.docks, self.steps[action])

    def new_quay(self):
        shutil.rmtree(self.quay, ignore_errors=True)
        run([STOCK, "init", "-q", "--bare", self.quay], self.top)

    def refs(self, repo):
        return run([STOCK, "for-each-ref"], repo)

    def reply(self):
        """What upload-pack answers to a request for the newest commit, after a line with its ID."""
        tip = run([STOCK, "rev-parse", "main"], self.harbour).strip()
        line = lambda text: b"%04x" % (len(text) + 4) + text
        asked = line(b"command=fetch") + b"0001" + line(b"no-progress\n") + line(b"ofs-delta\n")
        asked += line(b"want " + tip + b"\n") + line(b"done\n") + b"0000"
        answer = run([STOCK, "upload-pack", "--stateless-rpc", "."], self.harbour, asked, GIT_PROTOCOL="version=2")
        return tip + b"\n" + answer


class Case:
    """`words` go to the client; `before` runs untimed; `answer` turns the output into what must agree."""

    def __init__(self, repo, words, data=b"", before=None, answer=None, check=None):
        self.repo, self.words, self.data = repo, words, data
        self.before, self.answer, self.check = before, answer or (lambda out: out), check


def cases(lab):
    refs = ["for-each-ref", "refs/heads/pier-*"]
    index = os.path.join(lab.top, "out.idx")
    everything = f"file://{lab.harbour}", "+refs/*:refs/*"

    def indexed(out):
        with open(index, "rb") as f:
            made = f.read()
        os.chmod(index, 0o600)
        os.remove(index)
        return out, made

    def packed(out):
        # Two clients may choose different deltas, so the objects count, not the bytes.
        path = os.path.join(lab.top, "made.pack")
        with open(path, "wb") as f:
            f.write(out)
        run([STOCK, "index-pack", "-o", index, path], lab.top)
        with open(index, "rb") as f:
            rows = run([STOCK, "show-index"], lab.top, f.read())
        os.chmod(index, 0o600)
        os.remove(index)
        return sorted(row.split()[1] for row in rows.splitlines())

    def reach(question, form="", tidy=lambda out: out):
        word, place = question.split()
        option = [] if form else [f"--{word}=trip-{place}" if word == "contains" else f"--merged=trip-{place}"]
        return Case(
            lab.harbour,
            ["for-each-ref", f"--format=%(refname){form}", *option, "refs/heads/pier-*"],
            answer=tidy,
            check=lambda out: fixture("reach", question, data=out),
        )

    def based(out):
        return b"".join(row.split(b" ")[0] + b"\n" for row in out.splitlines() if row.endswith(b")"))

    def listed(op, *words):
        return Case(
            lab.crates,
            ["cat-file", "--batch-all-objects", *words],
            answer=(lambda out: sorted(out.splitlines())) if op == "unordered" else None,
            check=lambda out: fixture(op, cwd=lab.crates, data=out if isinstance(out, bytes) else b"".join(r + b"\n" for r in out)),
        )

    def change(action, *before):
        return Case(
            lab.docks,
            ["update-ref", "--stdin"],
            lab.steps[action],
            before=lambda: lab.new_docks(*before),
            answer=lambda out: (out, lab.refs(lab.docks)),
        )

    def fetched(out):
        run([STOCK, "fsck", "--connectivity-only"], lab.quay)
        return out, lab.refs(lab.quay)

    def filled():
        lab.new_quay()
        run([STOCK, "fetch", "-q", *everything], lab.quay)

    return {
        "start": Case(lab.harbour, ["rev-parse", "main"]),
        "hash/many-small": Case(lab.harbour, ["hash-object", "--stdin-paths"], lab.names),
        "hash/one-large": Case(lab.harbour, ["hash-object", lab.large]),
        "objects/metadata": listed("metadata", "--batch-check"),
        "objects/sorted": listed("sorted", "--batch-check=%(objectname)"),
        "objects/unordered": listed("unordered", "--unordered", "--batch-check=%(objectname)"),
        "contents/history": Case(lab.harbour, ["cat-file", "--batch", "--buffer"], lab.objects),
        "pack/make": Case(lab.harbour, ["pack-objects", "--stdout", "-q"], lab.objects, answer=packed),
        "pack/index": Case(lab.top, ["index-pack", "-o", index, lab.pack], answer=indexed),
        "refs/create": change("create"),
        "refs/move": change("move", "create"),
        "refs/delete": change("delete", "create", "move"),
        "refs/list": Case(lab.harbour, ["for-each-ref"]),
        "reach/ahead-behind": reach("ahead-behind 6840", " %(ahead-behind:trip-6840)"),
        "reach/is-base": reach("is-base 7160", " %(is-base:trip-7160)", based),
        "reach/merged": reach("merged 5240"),
        "reach/contains": reach("contains 1480"),
        "trees/compare": Case(lab.harbour, ["diff-tree", "-r", "trip-1200", "trip-7120"]),
        "trees/history": Case(lab.harbour, ["log", "--format=%H", "--name-only", "main"]),
        "base/all": Case(lab.harbour, ["merge-base", "--all", "pier-7191", "pier-7182"]),
        "fetch/everything": Case(lab.quay, ["fetch", "-q", *everything], before=lab.new_quay, answer=fetched),
        "fetch/nothing-new": Case(lab.quay, ["fetch", "-q", *everything], before=filled, answer=fetched),
    }


def timed(program, case, lab):
    if case.before:
        case.before()
    os.makedirs(case.repo, exist_ok=True)
    source, target = os.path.join(lab.top, "in"), os.path.join(lab.top, "out")
    with open(source, "wb") as f:
        f.write(case.data)
    with open(source, "rb") as given, open(target, "wb") as taken:
        start = time.perf_counter()
        done = subprocess.run([program, *case.words], cwd=case.repo, stdin=given, stdout=taken, stderr=subprocess.PIPE, env=ENV)
        spent = time.perf_counter() - start
    if done.returncode:
        raise ValueError(f"exit {done.returncode}: {done.stderr.decode(errors='replace')[:300]}")
    with open(target, "rb") as f:
        return spent * 1000, case.answer(f.read())


def measure(row, case, lab):
    ours, stock = [], []
    timed(CLIENT, case, lab)
    for turn in range(ROUNDS):
        for program in (CLIENT, STOCK) if turn % 2 else (STOCK, CLIENT):
            spent, answer = timed(program, case, lab)
            (ours if program == CLIENT else stock).append((spent, answer))
    if any(answer != stock[0][1] for _, answer in ours + stock):
        raise ValueError("the answers differ")
    if case.check:
        case.check(ours[0][1])
    ratios = sorted(a[0] / b[0] for a, b in zip(ours, stock))
    middle = [statistics.median(t for t, _ in side) for side in (ours, stock)]
    print(f"{row:24}{middle[0]:10.1f}{middle[1]:10.1f}{statistics.median(ratios):8.2f}{ratios[0]:8.2f}{ratios[-1]:7.2f}", flush=True)


def pack_checksum(reply):
    pos = reply.index(b"\n") + 1
    body = bytearray()
    in_pack = False
    while pos + 4 <= len(reply):
        head = reply[pos : pos + 4]
        pos += 4
        if head in (b"0000", b"0001", b"0002"):
            continue
        length = int(head, 16)
        payload = reply[pos : pos + length - 4]
        pos += length - 4
        if not in_pack:
            if payload == b"packfile\n":
                in_pack = True
        elif payload and payload[0] == 1:
            body.extend(payload[1:])
    if len(body) < 20 or hashlib.sha1(body[:-20]).digest() != body[-20:]:
        raise ValueError("corrupt upload-pack reply")
    return body[-20:].hex()


def library(row, lab):
    reply = lab.reply()
    wanted = len(run([STOCK, "rev-list", "--objects", "main"], lab.harbour).splitlines())
    root = run([STOCK, "rev-parse", "main^{tree}"], lab.harbour).strip().decode()
    expected = f"{wanted} {root} {pack_checksum(reply)}"
    spent = []
    for _ in range(ROUNDS + 1):
        start = time.perf_counter()
        got = fixture("receive", cwd=lab.quay, data=reply).decode().strip()
        spent.append((time.perf_counter() - start) * 1000)
        if got != expected:
            raise ValueError(f"receive returned {got!r} instead of {expected!r}")
    print(f"{row:24}{statistics.median(spent[1:]):10.1f}{'-':>10}{'-':>8}", flush=True)


def main():
    rows = [row.removeprefix("git/") for row in fixture("catalog").decode().split()]
    chosen = [row.removeprefix("git/") for row in sys.argv[4:]] or rows
    failed = 0
    with tempfile.TemporaryDirectory() as top:
        lab = Lab(top)
        known = cases(lab)
        if set(rows) != {*known, "fetch/library"}:
            sys.exit("the catalogue and this script name different rows")
        lab.new_quay()
        print(f"{'row':24}{'client ms':>10}{'stock ms':>10}{'ratio':>8}{'low':>8}{'high':>7}")
        for row in chosen:
            try:
                library(row, lab) if row == "fetch/library" else measure(row, known[row], lab)
            except (ValueError, SystemExit) as why:
                failed += 1
                print(f"{row:24}FAILED: {why}", flush=True)
    sys.exit(1 if failed else 0)


ENV = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
ENV |= {"LC_ALL": "C", "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": os.devnull}
ENV |= {"GIT_CONFIG_COUNT": "1", "GIT_CONFIG_KEY_0": "safe.directory", "GIT_CONFIG_VALUE_0": "*"}
ENV |= {f"GIT_{role}_{k}": v for role in ("AUTHOR", "COMMITTER") for k, v in WHO.items()}
if __name__ == "__main__":
    main()
