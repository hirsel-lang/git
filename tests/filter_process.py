"""A Git filter protocol v2 peer for the worktree comparisons."""
import sys

source = sys.stdin.buffer
sink = sys.stdout.buffer


def group():
    packets = []
    while True:
        header = source.read(4)
        if not header:
            raise SystemExit(0)
        size = int(header, 16)
        if not size:
            return packets
        assert 4 <= size <= 65520
        packets.append(source.read(size - 4))
        assert len(packets[-1]) == size - 4


def send(*packets):
    for packet in packets:
        sink.write(b"%04x" % (len(packet) + 4) + packet)
    sink.write(b"0000")
    sink.flush()


def record(event):
    with open(".git/requests", "ab") as log:
        log.write(event + b"\n")


assert group() == [b"git-filter-client\n", b"version=2\n"]
send(b"git-filter-server\n", b"version=2\n")
capabilities = [b"capability=clean\n", b"capability=smudge\n"]
offered = set(group())
assert offered.issuperset(capabilities)
if b"capability=delay\n" in offered:
    capabilities.append(b"capability=delay\n")
pending = {}
ready = set()
send(*capabilities)
record(b"started")
while True:
    fields = dict(packet.rstrip(b"\n").split(b"=", 1) for packet in group())
    operation = fields[b"command"]
    if operation == b"list_available_blobs":
        assert len(fields) == 1
        record(operation)
        names = [name for name in reversed(pending) if not name.startswith(b"delay-lost")]
        if b"delay-unasked.data" in pending:
            names = [b"a"]
        ready = set(names[:2])
        send(*(b"pathname=" + name + b"\n" for name in names[:2]))
        send(b"status=success\n")
        continue
    name = fields[b"pathname"]
    record(operation + b" " + name)
    data = b"".join(group())
    if name in pending:
        assert name in ready and not data and b"can-delay" not in fields
        data = pending.pop(name)
        ready.remove(name)
        if name.startswith(b"delay-fail"):
            send(b"status=error\n")
            continue
    elif name.startswith(b"delay") and fields.get(b"can-delay") == b"1":
        assert operation == b"smudge" and b"capability=delay\n" in capabilities
        pending[name] = data
        send(b"status=delayed\n")
        continue
    if name.startswith(b"abort"):
        send(b"status=abort\n")
        continue
    if name.startswith(b"error"):
        send(b"status=error\n")
        continue
    send(b"status=success\n")
    if name.startswith(b"die"):
        sink.write(b"000bpart")
        sink.flush()
        raise SystemExit(2)
    if name.startswith(b"empty"):
        data = b""
    elif operation == b"clean":
        data = data.upper()
    else:
        assert operation == b"smudge"
        data = data.lower()
    send(*(data[i:i+32000] for i in range(0, len(data), 32000)))
    if name.startswith(b"late"):
        send(b"status=error\n")
    else:
        send()
