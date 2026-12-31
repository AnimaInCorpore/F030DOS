"""A multiplication by a constant as shifts, additions and subtractions of two registers.

    steps(88) -> [("move", "d7", "x"), ("add", "d7", "d7"), ...]

The 68030's MULS.L takes 47 to 50 cycles in the Falcon, MULU.W about 34; a register operation
outside the instruction cache takes 4 (its one word from ST RAM), a shift a little more.
Target artefact: no DOS counterpart (the program itself has IMUL there).
"""
import functools

MOVE, SHIFT = 4, 5                              # cycles of a move or an addition, and of a shift
LONG, WORD = 46, 32                             # of the multiplications they replace
DEEP = 3                                        # steps searched blindly; the last two or three are found from the result


@functools.lru_cache(None)
def states():
    """Every pair (x, d7) of multiples reached in few steps, with its cheapest way there."""
    seen = {(1, None): (0, ())}
    new = dict(seen)
    for _ in range(DEEP):
        found = {}
        for (x, y), (cost, way) in new.items():
            def add(nx, ny, op, c):
                if not 0 < nx <= 1 << 16 or ny is not None and not 0 < ny <= 1 << 16:
                    return
                k = nx, ny
                n = cost + c
                if seen.get(k, (99,))[0] > n and found.get(k, (99,))[0] > n:
                    found[k] = n, way + (op,)
            for q in range(1, 9):
                add(x << q, y, ("lsl", q, "x"), SHIFT)
            add(x, x, ("move", "x", "d7"), MOVE)
            add(2 * x, y, ("add", "x", "x"), MOVE)
            if y is not None:
                for q in range(1, 9):
                    add(x, y << q, ("lsl", q, "d7"), SHIFT)
                add(x, 2 * y, ("add", "d7", "d7"), MOVE)
                add(x + y, y, ("add", "d7", "x"), MOVE)
                add(x - y, y, ("sub", "d7", "x"), MOVE)
                add(x, y + x, ("add", "x", "d7"), MOVE)
                add(x, y - x, ("sub", "x", "d7"), MOVE)
        for k, v in found.items():
            if seen.get(k, (99,))[0] > v[0]:
                seen[k] = v
        new = found
    return seen


@functools.lru_cache(None)
def steps(c, limit=LONG):
    """The cheapest way to x*c that costs less than `limit` cycles, or None."""
    if c == 0:
        return (("moveq", 0, "x"),)
    if c < 0:
        w = steps(-c, limit - MOVE)
        return None if w is None else w + (("neg", "x"),)
    if c > 1 << 16:
        return None
    best = [limit, None]

    def take(cost, way):
        if cost < best[0]:
            best[:] = cost, way
    for (x, y), (cost, way) in states().items():
        if cost >= best[0]:
            continue
        for q in range(9):
            if q and c & (1 << q) - 1:
                break
            t = c >> q
            end = (("lsl", q, "x"),) if q > 1 else (("add", "x", "x"),) if q else ()
            n = cost + (SHIFT if q > 1 else MOVE if q else 0)
            if x == t:
                take(n, way + end)
            if y is None:
                continue
            for op, r in ("add", t - x), ("sub", x - t):        # x + (y << p) = t, x - (y << p) = t
                if r > 0 and r % y == 0 and (v := r // y) & v - 1 == 0 and v <= 256:
                    p = v.bit_length() - 1
                    take(n + MOVE + (SHIFT if p > 1 else MOVE if p else 0), way + ((("lsl", p, "d7"),) if p > 1 else (("add", "d7", "d7"),) if p else ()) + ((op, "d7", "x"),) + end)
            for op, r in ("add", t - y), ("sub", t + y):         # (x << p) + y = t, (x << p) - y = t
                if r > 0 and r % x == 0 and (v := r // x) & v - 1 == 0 and v <= 256:
                    p = v.bit_length() - 1
                    take(n + MOVE + (SHIFT if p > 1 else MOVE if p else 0), way + ((("lsl", p, "x"),) if p > 1 else (("add", "x", "x"),) if p else ()) + ((op, "d7", "x"),) + end)
    return best[1]


def lines(c, x, size, limit):
    """The same as source lines for register x, or None."""
    w = steps(c, limit)
    if w is None:
        return None
    out = []
    for op, *arg in w:
        arg = [x if a == "x" else f"#{a}" if isinstance(a, int) else a for a in arg]
        out.append(f"{op}{'' if op == 'moveq' else '.' + size} {','.join(arg)}")
    return out


if __name__ == "__main__":
    import random
    import sys
    import time
    t = time.time()
    n = 0
    for c in list(range(-300, 1200)) + [1180, 2500, 4660, 59578]:
        for size, bits, limit in ("l", 32, LONG), ("w", 16, WORD):
            w = lines(c, "d0", size, limit)
            if w is None:
                continue
            for v in [0, 1, 0xFFFF, 0x7FFF, 0x8000, 0xFFFFFFFF] + [random.getrandbits(32) for _ in range(5)]:
                r = {"d0": v & (1 << bits) - 1, "d7": 0xDEADBEEF}
                for s in w:
                    op, arg = s.split()
                    a, b = arg.split(",") if "," in arg else (arg, arg)
                    k = int(a[1:]) if a[0] == "#" else r[a]
                    r[b] = {"move": k, "moveq": k, "add": r[b] + k, "sub": r[b] - k, "lsl": r[b] << k if a[0] == "#" else 0, "neg": -r[b]}[op.split(".")[0]] & (1 << bits) - 1
                assert r["d0"] == v * c & (1 << bits) - 1, (c, size, v, w)
            n += 1
    print(f"{n} sequences right, {len(states())} states, {time.time() - t:.1f} s")
    for c in map(int, sys.argv[1:]):
        print(c, lines(c, "d0", "l", LONG))
