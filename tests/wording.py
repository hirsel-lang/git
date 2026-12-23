"""wording.py EXPECTED ACTUAL: compares two table outputs, leaving out how help and advice are worded.

Every option with its arguments, the place of its description, and the presence of advice still have to match."""
import difflib
import re
import sys

COMMAND = re.compile(rb"\bgit(?: -\S+)* ([a-z][a-z-]*)")
REPORT = re.compile(rb"(?:error|fatal|warning|usage|hint): |=\d+$")
# A line of a message template that reports something: a file, a heading, a branch.
STATUS = re.compile(rb"#\t|#.*:$|# (?:On branch|Your branch|HEAD detached|Not currently|Author:|Committer:|Date:)")


def rows(path):
    """The lines of each row, with its command first."""
    out = [[]]
    with open(path, "rb") as file:
        for line in file.read().split(b"\n"):
            if line.startswith(b"$ "):
                out.append([])
            out[-1].append(line)
    return out


def reduced(lines):
    out = []
    usage = False
    steps = None
    for line in lines:
        begins = re.match(rb"(\S+) Commands:$", line)
        if begins:
            steps = begins[1]
        elif steps and line.startswith(steps):
            # The help below a list of steps: each command with its arguments, without the text around them.
            command = re.match(re.escape(steps) + rb" [a-z], [a-z].*?(?= = |$)", line)
            if not command:
                continue
            line = command[0] + b" = ..."
        else:
            steps = None
        if re.match(rb"(?:usage|   or): ", line):
            usage = True
        elif re.match(rb"=\d+$", line):
            usage = False
        if re.match(rb"hint:", line):
            line = b"hint: ..."
        elif usage and re.match(rb"    -.{20} \S", line):
            line = line[:25].rstrip() + b"  ..."
        elif usage and re.match(rb" {26}\S", line):
            if out[-1].endswith(b"  ..."):
                continue
            line = b" " * 26 + b"  ..."
        if line == b"hint: ..." and out and out[-1] == line:
            continue
        out.append(line)
    return out


def guidance(lines):
    """The commands that a passage of advice without `hint: ` names, or None if it is something else."""
    if any(REPORT.match(line) for line in lines):
        return None
    return {name for line in lines for name in COMMAND.findall(line)}


def template(lines):
    """Whether a passage is only prose for the person who edits a message."""
    return all(line.startswith(b"#") and not STATUS.match(line) for line in lines) and lines[-1:] and lines[-1].endswith(b".")


def after_error(lines, a, b):
    """Whether whole sentences follow an error line: they say what to do about it."""
    passage = lines[a:b]
    return (a > 0 and re.match(rb"(?:Rebasing \(\d+/\d+\)|.*\r)?error: ", lines[a - 1]) and passage and passage[-1].endswith(b".")
            and re.match(rb"[A-Z]", passage[0]) and not any(REPORT.match(line) for line in passage))


def changes(expected, actual):
    """The differing passages. A blank or indented line between two of them belongs to it."""
    out = []
    match = difflib.SequenceMatcher(None, expected, actual, autojunk=False)
    for kind, a, b, c, d in match.get_opcodes():
        if kind == "equal":
            continue
        if out and all(re.match(rb"#?(?:\t|$)|\s", line) for line in expected[out[-1][1]:a]):
            a, c = out[-1][0], out[-1][2]
            out.pop()
        out.append((a, b, c, d))
    return out


def same(expected, actual):
    for a, b, c, d in changes(expected, actual):
        if template(expected[a:b]) and template(actual[c:d]):
            continue
        if after_error(expected, a, b) and after_error(actual, c, d):
            continue
        stock, ours = guidance(expected[a:b]), guidance(actual[c:d])
        if not stock or not ours or not stock & ours:
            return False
    return True


expected, actual = rows(sys.argv[1]), rows(sys.argv[2])
wrong = len(expected) != len(actual)
for stock, ours in zip(expected, actual):
    if stock == ours:
        continue
    stock, ours = reduced(stock), reduced(ours)
    if not same(stock, ours):
        wrong = True
        sys.stdout.flush()
        for line in list(difflib.diff_bytes(difflib.unified_diff, stock, ours, b"stock", b"client", lineterm=b"", n=1))[:40]:
            sys.stdout.buffer.write(line + b"\n")
sys.exit(wrong)
