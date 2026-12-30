"""List (and optionally extract selected files from) an ISO 9660 image. Read-only."""
import os
import struct
import sys


def walk(f, lba, size, prefix, out, seen):
    if lba in seen:
        return
    seen.add(lba)
    f.seek(lba * 2048)
    data = f.read(size)
    i = 0
    while i < len(data):
        n = data[i]
        if n == 0:
            i = (i // 2048 + 1) * 2048
            continue
        rec = data[i:i + n]
        i += n
        elba = struct.unpack_from("<I", rec, 2)[0]
        esize = struct.unpack_from("<I", rec, 10)[0]
        flags = rec[25]
        nlen = rec[32]
        name = rec[33:33 + nlen]
        if name in (b"\x00", b"\x01"):
            continue
        name = name.decode("latin1").split(";")[0]
        path = prefix + name
        if flags & 2:
            out.append((path + "/", elba, esize))
            walk(f, elba, esize, path + "/", out, seen)
        else:
            out.append((path, elba, esize))


def listing(iso):
    with open(iso, "rb") as f:
        f.seek(16 * 2048)
        pvd = f.read(2048)
        assert pvd[1:6] == b"CD001", "not ISO9660"
        root = pvd[156:156 + 34]
        lba = struct.unpack_from("<I", root, 2)[0]
        size = struct.unpack_from("<I", root, 10)[0]
        out = []
        walk(f, lba, size, "", out, set())
        return out


if __name__ == "__main__":
    iso = sys.argv[1]
    entries = listing(iso)
    if len(sys.argv) == 2:
        for path, lba, size in entries:
            print(f"{size:>11}  {path}")
    else:
        dest = sys.argv[2]
        wanted = [w.upper() for w in sys.argv[3:]]
        with open(iso, "rb") as f:
            for path, lba, size in entries:
                if path.endswith("/") or path.upper() not in wanted:
                    continue
                safe = os.path.basename(path)
                f.seek(lba * 2048)
                with open(os.path.join(dest, safe), "xb") as g:
                    g.write(f.read(size))
                print("extracted", safe, size)
