#!/usr/bin/env python3
"""The game's own LZSS compressor for `.ARK` records: the shipped bytes come out again, 200 of 200.

DOS: insert 0x91B90, delete 0x91DCC, encode 0x92325 (file offsets in UW2.EXE); record:
analysis/data-formats.md, "Re-compressed".  It is Haruhiko Okumura's program: one binary tree of
strings for each first byte, in which the last string of 18 equal bytes takes the place of
the one before.  Which of several longest matches is taken follows from the trees, hence from the
order in which strings came and went.
"""
N, F, THRESHOLD, NIL = 4096, 18, 2, 4096


def compress(data):
    data = bytes(data)
    if not data:
        return b""
    # the ring, its first 17 bytes once more behind it; spaces in front of the text
    text = bytearray(b" " * (N - F)) + bytearray(F + F - 1)
    small, great, up = [NIL] * (N + 1), [NIL] * (N + 257), [NIL] * (N + 1)
    pos = length = 0

    def hang(p, q):
        """q takes p's place under p's parent."""
        a = up[p]
        up[q] = a
        if great[a] == p:
            great[a] = q
        else:
            small[a] = q
        up[p] = NIL

    def insert(r):
        nonlocal pos, length
        key = text[r:r + F]
        great[r] = small[r] = NIL
        length = 0
        c, p = 1, N + 1 + key[0]
        while True:
            side = great if c >= 0 else small
            if side[p] == NIL:
                side[p], up[r] = r, p
                return
            p = side[p]
            i = 1
            while i < F:
                c = key[i] - text[p + i]
                if c:
                    break
                i += 1
            if i > length:
                pos, length = p, i
                if i == F:
                    break
        small[r], great[r] = small[p], great[p]
        up[small[p]] = up[great[p]] = r
        hang(p, r)

    def delete(p):
        if up[p] == NIL:
            return
        if great[p] == NIL:
            q = small[p]
        elif small[p] == NIL:
            q = great[p]
        else:
            q = small[p]
            if great[q] != NIL:
                while great[q] != NIL:
                    q = great[q]
                great[up[q]], up[small[q]] = small[q], up[q]
                small[q], up[small[p]] = small[p], q
            great[q], up[great[p]] = great[p], q
        hang(p, q)

    out, group, bit = bytearray(), bytearray(1), 1
    s, r, at = 0, N - F, min(F, len(data))
    text[r:r + at] = data[:at]
    left = at
    for i in range(1, F + 1):
        insert(r - i)
    insert(r)
    while left > 0:
        n = min(length, left)
        if n <= THRESHOLD:
            n = 1
            group[0] |= bit
            group.append(text[r])
        else:
            group += bytes((pos & 0xFF, pos >> 4 & 0xF0 | n - THRESHOLD - 1))
        bit = bit * 2 & 0xFF
        if not bit:
            out += group
            group, bit = bytearray(1), 1
        for i in range(n):
            delete(s)
            if at < len(data):
                text[s] = data[at]
                if s < F - 1:
                    text[s + N] = data[at]
                at += 1
            else:
                left -= 1
            s, r = s + 1 & N - 1, r + 1 & N - 1
            if left:
                insert(r)
    return bytes(out + group) if len(group) > 1 else bytes(out)
