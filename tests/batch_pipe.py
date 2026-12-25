"""Holds `cat-file --batch` and its relatives open and waits for each answer before asking on.

usage: batch_pipe.py CLIENT < names

Stock Git run once on the complete requests of a step says which bytes must arrive while the
input stays open. A client that waits for more input first is reported as late.
"""

import os
import select
import subprocess
import sys
import threading

LIMIT = 10


def stock(options, asked):
    return subprocess.run(["git", "cat-file", *options], input=asked, stdout=subprocess.PIPE, check=True).stdout


def receive(source, want):
    got = b""
    while len(got) < want and select.select([source], [], [], LIMIT)[0]:
        part = os.read(source, 1 << 16)
        if not part:
            break
        got += part
    return got


def talk(client, title, options, steps, end=b"\n", held=False):
    """Every step is one write. With `held`, answers are due only after a `flush` line."""
    child = subprocess.Popen(
        [client, "cat-file", *options], stdin=subprocess.PIPE, stdout=subprocess.PIPE, bufsize=0
    )
    source = child.stdout.fileno()
    sent, seen, said = b"", 0, []
    for step in steps:
        writer = threading.Thread(target=child.stdin.write, args=(step,), daemon=True)
        writer.start()
        sent += step
        due = sent[: sent.rfind(end) + 1]
        if held:
            due = due[: due.rfind(b"flush\n") + 6] if b"flush\n" in due else b""
        whole = stock(options, due) if due else b""
        got = receive(source, len(whole) - seen)
        said.append("ok" if got == whole[seen:] else "late" if whole[seen:].startswith(got) else "wrong")
        seen = len(whole)
        if said[-1] != "ok":
            child.kill()
            break
        writer.join()
    child.stdin.close()
    if said[-1] == "ok":
        said.append("ok" if child.stdout.read() == stock(options, sent)[seen:] else "wrong")
    print(title, " ".join(said), child.wait())


def changing(client):
    """References that change between two questions, for a client and stock Git held open alike."""

    def git(*words, given=None):
        return subprocess.run(["git", *words], input=given, stdout=subprocess.PIPE, check=True).stdout

    tree = git("write-tree").strip().decode()
    ids = [git("commit-tree", "-m", str(i), tree).strip().decode() for i in range(3)]
    names = [f"refs/heads/n{i:04}" for i in range(900)]
    made = "".join(f"create {name} {ids[0]}\n" for name in names).encode()
    changes = [
        ("nothing", lambda: None),
        ("loose over packed", lambda: git("update-ref", names[7], ids[1])),
        ("packed anew", lambda: git("pack-refs", "--all", "--prune")),
        ("deleted", lambda: git("update-ref", "-d", names[8])),
        ("added and packed", lambda: (git("update-ref", "refs/heads/n0008x", ids[2]), git("pack-refs", "--all"))),
        ("many packed", lambda: (git("update-ref", "--stdin", given=made.replace(b"create", b"update").replace(
            ids[0].encode(), ids[2].encode())), git("pack-refs", "--all"))),
        ("deleted again", lambda: git("update-ref", "-d", names[9])),
    ]
    asked = [n.encode() + b"\n" for n in [*names[5:12], "n0008x", "n0899", "heads/n0000", "nope"]]
    said = {}
    for who in ["git", client]:
        git("update-ref", "--stdin", given=made)
        git("pack-refs", "--all")
        child = subprocess.Popen(
            [who, "cat-file", "--batch-check"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, bufsize=0
        )
        said[who] = []
        for _, change in changes:
            change()
            for name in asked * 3:
                child.stdin.write(name)
                said[who].append(child.stdout.readline())
        child.stdin.close()
        child.wait()
        git("update-ref", "--stdin", given=git("for-each-ref", "--format=delete %(refname)", "refs/heads/n*"))
    each = 3 * len(asked)
    for i, (title, _) in enumerate(changes):
        mine, theirs = (said[who][i * each : (i + 1) * each] for who in [client, "git"])
        print("references,", title, "ok" if mine == theirs else "wrong")


def main():
    client = sys.argv[1]
    names = sys.stdin.buffer.read().split()
    lines = [n + b"\n" for n in names]
    odd = [names[0][:9] + b"\n", b"no such\n", b"\n", b"1" * len(names[0]) + b"\n", b"HEAD\n"]
    mixed = b"".join(lines[:6] + odd[:2] + lines[6:14] + odd[2:] + lines[14:17])
    cut = b"".join(lines[20:33])
    many = b"".join(lines * (400000 // len(b"".join(lines)) + 1))
    for form in ["--batch", "--batch-check", "--batch=%(objectname) %(rest)"]:
        talk(client, form + " one at a time", [form], lines[:12] + odd + lines[:3])
        talk(client, form + " together", [form], [mixed, lines[3], mixed, cut])
        talk(client, form + " cut", [form], [cut[:-9], cut[-9:] + cut[:7], cut[7:60], cut[60:], names[2]])
    talk(client, "check, more than one read", ["--batch-check"], [many, lines[0], many[:-5], many[-5:]])
    turned = mixed.replace(b"\n", b"\0")
    talk(client, "-Z", ["--batch", "-Z"], [turned, turned[:-9], turned[-9:]], b"\0")
    asked = [(b"info ", b"contents ")[i % 3 == 0] + n for i, n in enumerate(lines[:20])]
    command = b"".join(asked)
    talk(client, "command", ["--batch-command"], asked[:5] + [command, command[:-9], command[-9:]])
    talk(
        client,
        "command, held",
        ["--batch-command", "--buffer"],
        [asked[0] + b"flush\n", command + b"flush\n", command[:-9], command[-9:] + b"flu", b"sh\n", command],
        held=True,
    )
    for form in ["--batch", "--batch-check"]:
        whole = stock([form, "--buffer"], mixed + cut)
        done = subprocess.run([client, "cat-file", form, "--buffer"], input=mixed + cut, stdout=subprocess.PIPE)
        print(form, "--buffer", done.stdout == whole, done.returncode)
    changing(client)


main()
