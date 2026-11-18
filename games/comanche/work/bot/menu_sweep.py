#!/usr/bin/env python3
"""Work every menu option of the port once and record what it did.

N/A - target harness. Drives the 68060 image under the F030Arcade Hatari
through fsession (the FIFO-free channel), so it runs on the Windows host.

  python3 work/bot/menu_sweep.py <release-dir> <out-dir>

Three program runs, because two of the options end the program:
  A  the main menu's screens, the mission list's gate and the briefing, then
     one flight: every options-bar item, the KYLE cheat column, and Abort
     Mission to the debrief;
  B  a second flight that leaves through the bar's Exit to DOS;
  C  the main menu's Exit to DOS.

For every item it records the state before and after (settings block, the
variables the option drives, screen and message), a screenshot, and for the
options that change the flight picture a pixel difference against a
same-length no-change interval. COMANCHE.NAM and COMANCHE.MNU are restored
afterwards, so the sweep leaves the staged release as it found it.
"""
import json, pathlib, shutil, sys, time, traceback
sys.path.insert(0, str(pathlib.Path(__file__).parent))
from fsession import Session, K

# SHIFT (left) dismisses message boxes in flight without firing, as Space would.
K.update(K_=0x25, Y=0x15, L=0x26, DEL=0x53, O=0x18, T=0x14, J=0x24, SHIFT=0x2A)

MAIN_ROWS = ["Begin Mission", "Your Stats", "Choose Another Pilot", "RAH-66 Overview",
             "Demo", "Credits", "Exit to DOS"]
# The options bar: (column, row) -> name, as menu_confirm packs (col << 4) | row.
GAME = {(0, 0): "About Comanche", (0, 1): "Return to Game", (0, 2): "Save Menu Settings",
        (0, 3): "Abort Mission", (0, 4): "Exit to DOS"}
DETAIL = {(1, 0): "Detail High", (1, 1): "Detail Medium", (1, 2): "Detail Low",
          (1, 4): "Clouds", (1, 5): "Small Pixels"}
CONTROL = {(2, 0): "Sound Loud", (2, 1): "Sound Soft", (2, 2): "Sound Off",
           (2, 4): "Music Loud", (2, 5): "Music Soft", (2, 6): "Music Off",
           (2, 8): "ThrustMaster Joystick", (2, 9): "Flightstick w/Throttle",
           (2, 10): "Normal Joystick", (2, 11): "Keyboard",
           (2, 13): "ThrustMaster WCS", (2, 14): "Rotor Control (pedals)"}
OPTIONS = {(3, 0): "Artificial Horizon", (3, 1): "HID Indicators", (3, 2): "HID Compass"}
CHEAT = {(4, 0): "Fix Damage", (4, 1): "Reload"}
SETTING_NAMES = ["detail", "sound", "music", "control", "clouds", "small_pixels",
                 "art_horizon", "hid_indicators", "hid_compass", "tm_wcs", "rotor_pedals"]


class Sweep:
    def __init__(self, release, out):
        self.release = pathlib.Path(release).resolve()
        self.out = pathlib.Path(out).resolve()
        self.out.mkdir(parents=True, exist_ok=True)
        self.results = []
        self.log = open(self.out / "sweep.log", "a", encoding="utf-8")
        self.s = None

    def note(self, m):
        print(m, flush=True)
        self.log.write(m + "\n")
        self.log.flush()

    def record(self, menu, item, verdict, detail, shot=None, **extra):
        r = dict(menu=menu, item=item, verdict=verdict, detail=detail,
                 shot=str(shot.relative_to(self.out)) if shot else None, **extra)
        self.results.append(r)
        self.note(f"[{verdict:>5}] {menu} / {item}: {detail}")
        json.dump(self.results, open(self.out / "results.json", "w"), indent=1)

    # --- helpers --------------------------------------------------------------
    def st(self):
        st = self.s.state()
        if st is None:
            raise RuntimeError("no state: the program stopped answering")
        return st

    def until(self, pred, timeout=30, step=4):
        t0 = time.time()
        while time.time() - t0 < timeout:
            st = self.s.state()
            if st is not None and pred(st):
                return st
            if not self.s.alive():
                return None
            self.s.frames(step)
        return self.s.state()

    def shot(self, name):
        r = self.s.shot(name)
        return r[0] if r else None

    def fb(self, name):
        r = self.s.shot(name)
        return (r[0], r[1].read_bytes()) if r else (None, b"")

    @staticmethod
    def diff(a, b):
        n = min(len(a), len(b)) // 2
        return sum(1 for i in range(0, n * 2, 2) if a[i:i + 2] != b[i:i + 2])

    def settings(self, st):
        return dict(zip(SETTING_NAMES, st.settings))

    def main_select(self, row):
        st = self.until(lambda t: t.screen and t.screen_id == 0, 30)
        for _ in range(12):
            if st.sel == row:
                break
            self.s.tap(K["DOWN"] if st.sel < row else K["UP"])
            st = self.st()
        return st.sel == row

    def boot_to_main(self):
        self.until(lambda t: t.attract or t.screen, 60)
        self.s.frames(30)
        self.s.tap(K["SPACE"])
        return self.until(lambda t: t.screen and t.screen_id == 0, 30)

    # --- the bar --------------------------------------------------------------
    def bar_open(self):
        st = self.st()
        if not st.menu:
            self.s.tap(K["ESC"])
            st = self.until(lambda t: t.menu and t.menu_ready, 10, 1)
        return st

    def bar_close(self):
        st = self.st()
        if st.menu:
            self.s.tap(K["ESC"])
            st = self.until(lambda t: not t.menu, 10, 1)
        return st

    def bar_goto(self, col, row):
        st = self.bar_open()
        for _ in range(12):
            if st.menu_col == col:
                break
            self.s.tap(K["RIGHT"])
            st = self.st()
        for _ in range(20):
            if st.menu_row == row:
                break
            self.s.tap(K["DOWN"] if st.menu_row < row else K["UP"])
            st = self.st()
        return st if (st.menu_col, st.menu_row) == (col, row) else None

    def bar_choose(self, col, row):
        st = self.bar_goto(col, row)
        if st is None:
            return None, None
        before = st
        self.s.tap(K["RET"])
        self.s.frames(3)
        return before, self.st()

    # --- run A: screens --------------------------------------------------------
    def main_menu(self):
        st = self.boot_to_main()
        if not st or st.screen_id != 0:
            self.record("Main", "(reach)", "FAIL", "Space in the attract did not reach the main menu",
                        self.shot("main-fail"))
            return False
        self.record("Main", "(reach)", "PASS", f"Space leaves the attract; {st.count} rows",
                    self.shot("main"))

        # Your Stats: screen 8 until a key
        self.main_select(1); self.s.tap(K["RET"])
        st = self.until(lambda t: t.screen_id == 8, 10)
        p = self.shot("main-stats")
        ok = st.screen_id == 8
        self.s.tap(K["ESC"]); back = self.until(lambda t: t.screen_id == 0, 10)
        self.record("Main", "Your Stats", "PASS" if ok and back.screen_id == 0 else "FAIL",
                    f"screen {st.screen_id} (want 8), back to {back.screen_id}", p)

        # RAH-66 Overview: the ZOVE animation until a key
        self.main_select(3); self.s.tap(K["RET"]); self.s.frames(20)
        st = self.st(); p = self.shot("main-overview")
        self.s.tap(K["SPACE"]); back = self.until(lambda t: t.screen and t.screen_id == 0, 20)
        ok = st.attract and not st.screen
        self.record("Main", "RAH-66 Overview", "PASS" if ok and back and back.screen_id == 0 else "FAIL",
                    f"during: scr={st.screen}:{st.screen_id} attr={st.attract}; key returns to {back.screen_id if back else None}", p)

        # Credits: screen 4 until a key
        self.main_select(5); self.s.tap(K["RET"])
        st = self.until(lambda t: t.screen_id == 4, 10); p = self.shot("main-credits")
        ok = st.screen_id == 4
        self.s.tap(K["SPACE"]); back = self.until(lambda t: t.screen_id == 0, 10)
        self.record("Main", "Credits", "PASS" if ok and back.screen_id == 0 else "FAIL",
                    f"screen {st.screen_id} (want 4), back to {back.screen_id}", p)

        # Demo: a recorded flight, any key back to the menu
        self.main_select(4); self.s.tap(K["RET"])
        st = self.until(lambda t: t.demo or t.attract, 20); self.s.frames(300)
        st = self.st(); p = self.shot("main-demo")
        ok = bool(st.demo or st.attract)
        self.s.tap(K["SPACE"]); back = self.until(lambda t: t.screen and t.screen_id == 0, 30)
        self.record("Main", "Demo", "PASS" if ok and back and back.screen_id == 0 else "FAIL",
                    f"demo={st.demo} attract={st.attract} iter={st.iter}; key returns to {back.screen_id if back else None}", p)

        # Choose Another Pilot: the roster (screen 3); Delete opens the name box (9)
        self.main_select(2); self.s.tap(K["RET"])
        st = self.until(lambda t: t.screen_id == 3, 10); p = self.shot("main-pilots")
        ok = st.screen_id == 3
        pilots = st.count
        self.s.tap(K["DEL"]); nm = self.until(lambda t: t.screen_id == 9, 10)
        p2 = self.shot("main-pilot-name")
        named = nm.screen_id == 9
        for c in (K["B"], K["O"], K["T"]):
            self.s.tap(c)
        self.s.tap(K["RET"]); st2 = self.until(lambda t: t.screen_id == 3, 10)
        p3 = self.shot("main-pilot-renamed")
        self.s.tap(K["RET"]); back = self.until(lambda t: t.screen_id == 0, 10)
        self.record("Main", "Choose Another Pilot", "PASS" if ok and back.screen_id == 0 else "FAIL",
                    f"roster screen {st.screen_id} (want 3), {pilots} rows; Return picks and returns to {back.screen_id}", p)
        self.record("Main", "New pilot name (Delete, type, Return)",
                    "PASS" if named and st2.screen_id == 3 else "FAIL",
                    f"name box screen {nm.screen_id} (want 9); after Return screen {st2.screen_id}", p2)
        return True

    def begin_mission(self):
        self.main_select(0); self.s.tap(K["RET"])
        st = self.until(lambda t: t.screen_id in (1, 2), 10)
        if st.screen_id == 1:
            p = self.shot("begin-campaign")
            self.record("Begin Mission", "Campaign select", "PASS",
                        f"screen 1, {st.count} campaigns, sel {st.sel}", p)
            for _ in range(4):
                if st.sel == 0:
                    break
                self.s.tap(K["UP"]); st = self.st()
            self.s.tap(K["RET"])
        st = self.until(lambda t: t.screen_id == 2, 10)
        self.s.frames(10); st = self.st()
        p = self.shot("begin-missions")
        ink = st.ink[:st.count]
        self.record("Begin Mission", "Mission list", "PASS" if st.screen_id == 2 else "FAIL",
                    f"screen {st.screen_id}, rows {st.count}, colours {ink!r}", p)
        return st

    def mission_gate_and_briefing(self, st):
        ink = st.ink[:st.count]
        locked = [i for i, c in enumerate(ink) if c == "o"]
        if locked:
            row = locked[0]
            while st.sel != row:
                self.s.tap(K["DOWN"] if st.sel < row else K["UP"]); st = self.st()
            self.s.tap(K["RET"])
            lk = self.until(lambda t: t.screen_id == 6, 10); p = self.shot("begin-locked")
            self.s.tap(K["SPACE"]); back = self.until(lambda t: t.screen_id == 2, 10)
            self.record("Begin Mission", "Locked (orange) mission",
                        "PASS" if lk.screen_id == 6 and back.screen_id == 2 else "FAIL",
                        f"row {row}: screen {lk.screen_id} (want 6), key back to {back.screen_id}", p)
            st = back
        else:
            self.record("Begin Mission", "Locked (orange) mission", "SKIP",
                        "no orange row in this roster's list", None)
        green = [i for i, c in enumerate(st.ink[:st.count]) if c == "g"] or [0]
        row = green[0]
        while st.sel != row:
            self.s.tap(K["DOWN"] if st.sel < row else K["UP"]); st = self.st()
        # reject first
        self.s.tap(K["RET"]); br = self.until(lambda t: t.screen_id == 7, 10)
        p = self.shot("begin-briefing")
        self.s.tap(K["DOWN"]); self.s.tap(K["RET"])
        back = self.until(lambda t: t.screen_id == 2, 10)
        self.record("Begin Mission", "Briefing: I reject this mission",
                    "PASS" if br.screen_id == 7 and back.screen_id == 2 else "FAIL",
                    f"briefing screen {br.screen_id} (want 7), reject returns to {back.screen_id}", p)
        return row

    def accept(self, row):
        st = self.st()
        while st.sel != row:
            self.s.tap(K["DOWN"] if st.sel < row else K["UP"]); st = self.st()
        self.s.tap(K["RET"]); self.until(lambda t: t.screen_id == 7, 10)
        self.s.tap(K["RET"])
        st = self.until(lambda t: t.flying and t.iter > 30, 90, 10)
        return st

    # --- run A: the flight -----------------------------------------------------
    def flight_view(self, name, wait=40):
        self.bar_close()
        self.s.frames(wait)
        return self.fb(name)

    def visual(self, menu, col, row, name, revert=True):
        """Toggle/choose an option and compare the flight picture."""
        p0, a = self.flight_view(f"fv-{name}-a")
        _, a2 = self.flight_view(f"fv-{name}-a2")
        noise = self.diff(a, a2)
        before, after = self.bar_choose(col, row)
        if before is None:
            self.record(menu, name, "FAIL", "could not reach the line in the bar", None)
            return
        p1, b = self.flight_view(f"fv-{name}-b")
        change = self.diff(a2, b)
        sb, sa = self.settings(before), self.settings(after)
        moved = {k: (sb[k], sa[k]) for k in sb if sb[k] != sa[k]}
        extra = dict(settings_changed=moved, pixels_noise=noise, pixels_changed=change,
                     sky=(before.sky, after.sky), lowres=(before.lowres, after.lowres),
                     dtl=(before.dtl, after.dtl))
        # HUD elements are thin (the horizon reference is a dashed line), so
        # the bar is relative to the unchanged-interval noise, not an area.
        verdict = "PASS" if moved and change > max(3 * noise, 20) else ("NOEFF" if moved else "FAIL")
        self.record(menu, name, verdict,
                    f"setting {moved}; picture {change} px changed vs {noise} px between two unchanged frames",
                    p1, **extra)
        if revert:
            self.bar_choose(col, row)

    def radio(self, menu, col, row, name, check):
        before, after = self.bar_choose(col, row)
        if before is None:
            self.record(menu, name, "FAIL", "could not reach the line in the bar", None)
            return after
        p = self.shot(f"bar-{name.replace(' ', '_').replace('/', '_')}")
        sb, sa = self.settings(before), self.settings(after)
        moved = {k: (sb[k], sa[k]) for k in sb if sb[k] != sa[k]}
        verdict, why = check(before, after)
        self.record(menu, name, verdict, f"setting {moved or 'unchanged'}; {why}", p,
                    settings_after=self.settings(after))
        return after

    def flight(self):
        st = self.st()
        self.record("Flight", "(start)", "PASS" if st.flying else "FAIL",
                    f"mission flying: {st.summary()}", self.shot("flight-start"))
        if not st.flying:
            return False

        # Return to Game first: open, choose, closed?
        before, after = self.bar_choose(0, 1)
        p = self.shot("bar-return")
        self.record("Options bar / Game", "Return to Game",
                    "PASS" if before and before.menu and not after.menu else "FAIL",
                    f"menu_open {before.menu if before else None} -> {after.menu if after else None}", p)
        # Esc closes as well
        self.bar_open(); o = self.st(); self.s.tap(K["ESC"]); c = self.until(lambda t: not t.menu, 5, 1)
        self.record("Options bar / Game", "Esc opens and closes the bar",
                    "PASS" if o.menu and not c.menu else "FAIL", f"open={o.menu} after Esc={c.menu}", None)

        # About: a box until a key
        before, after = self.bar_choose(0, 0)
        p = self.shot("bar-about")
        msg = after.message if after else None
        self.s.tap(K["SHIFT"]); self.s.frames(3); cleared = self.st()
        self.record("Options bar / Game", "About Comanche",
                    "PASS" if msg == 1 and cleared.message == 0 else "FAIL",
                    f"menu_message {msg} (want 1), after a key {cleared.message}", p)

        # Detail: visual for each level, ending on High; Clouds, Small Pixels
        self.visual("Options bar / Detail", 1, 2, "Detail Low", revert=False)
        self.visual("Options bar / Detail", 1, 1, "Detail Medium", revert=False)
        self.visual("Options bar / Detail", 1, 0, "Detail High", revert=False)
        self.visual("Options bar / Detail", 1, 4, "Clouds")
        self.visual("Options bar / Detail", 1, 5, "Small Pixels")

        # Sound radios: snd_mode/curve
        def sound(want):
            def chk(b, a):
                ok = a.settings[1] == want
                return ("PASS" if ok else "FAIL",
                        f"snd_mode {b.snd_mode}->{a.snd_mode}, curve ${b.snd_curve:x}->${a.snd_curve:x}, digital {a.snd_digital}")
            return chk
        self.radio("Options bar / Control", 2, 1, "Sound Soft", sound("1"))
        self.radio("Options bar / Control", 2, 2, "Sound Off", sound("2"))
        self.radio("Options bar / Control", 2, 0, "Sound Loud", sound("0"))

        def music(want, master, enable):
            def chk(b, a):
                ok = a.settings[2] == want and (master is None or a.music_master == master) \
                    and a.music_enable == enable
                return ("PASS" if ok else "FAIL",
                        f"master {b.music_master:#x}->{a.music_master:#x}, enable ${b.music_enable:x}->${a.music_enable:x}")
            return chk
        self.radio("Options bar / Control", 2, 5, "Music Soft", music("1", 0x73, 0x5000))
        self.radio("Options bar / Control", 2, 6, "Music Off", music("2", None, 0x4000))
        self.radio("Options bar / Control", 2, 4, "Music Loud", music("0", 0xFA, 0x5000))

        def ctl(want):
            def chk(b, a):
                return ("INERT" if a.settings[3] == want else "FAIL",
                        "stored; the port reads the keyboard only (by design)")
            return chk
        for (col, row), name in CONTROL.items():
            if row in (8, 9, 10):
                self.radio("Options bar / Control", col, row, name, ctl(str(row - 8)))
        self.radio("Options bar / Control", 2, 11, "Keyboard", lambda b, a: (
            "PASS" if a.settings[3] == "3" else "FAIL", "the keyboard layout the port reads"))

        def tog(idx, note):
            def chk(b, a):
                flipped = b.settings[idx] != a.settings[idx]
                return ("PASS" if flipped else "FAIL", note)
            return chk
        self.radio("Options bar / Control", 2, 13, "ThrustMaster WCS",
                   tog(9, "flips [00025DDD]; game_command_keys reads it for the WCS key layout"))
        self.bar_choose(2, 13)
        self.radio("Options bar / Control", 2, 14, "Rotor Control (pedals)",
                   tog(10, "flips [00025DDE]; no pedal device is ported (demo.s), so stored only"))
        self.bar_choose(2, 14)
        cal_before = self.st(); self.bar_close(); self.s.tap(K["J"]); self.s.frames(5)
        cal = self.st()
        self.record("Options bar / Control", 'Calibrate Joystick "J"', "INERT",
                    f"not a selectable line (its text is the shortcut); J in flight: screen {cal.screen}, menu {cal.menu}, still flying {cal.flying} - not carried (docs: joystick calibration)",
                    self.shot("flight-J"))

        for (col, row), name in OPTIONS.items():
            self.visual("Options bar / Options", col, row, name)

        # Save Menu Settings: COMANCHE.MNU rewritten
        mnu = self.release / "COMANCHE.MNU"
        t0 = mnu.stat().st_mtime if mnu.exists() else 0
        self.bar_choose(1, 2)            # change something to see it in the file: Detail Low
        before, after = self.bar_choose(0, 2)
        p = self.shot("bar-save")
        self.s.tap(K["SHIFT"]); self.s.frames(5)
        data = mnu.read_bytes() if mnu.exists() else b""
        ok = after and after.message == 2 and len(data) == 35 and data[24:25] == b"2"
        self.record("Options bar / Game", "Save Menu Settings", "PASS" if ok else "FAIL",
                    f"menu_message {after.message if after else None} (want 2); COMANCHE.MNU {len(data)} bytes, settings {data[24:35]!r}, rewritten {mnu.stat().st_mtime > t0 if mnu.exists() else False}",
                    p)
        self.bar_choose(1, 0)            # back to High

        # KYLE: Backspace held, K Y L E
        o = self.bar_open()
        had = o.cheat_column
        self.s.key(K["BS"]); self.s.frames(1)
        for c in (K["K_"], K["Y"], K["L"], K["E"]):
            self.s.tap(c)
        self.s.key(K["BS"] | 0x80); self.s.frames(3)
        st = self.st(); p = self.shot("bar-kyle")
        self.record("Options bar / Cheat", "KYLE (Backspace + K Y L E)",
                    "PASS" if st.cheat_column and not had else "FAIL",
                    f"Cheat column shown {had} -> {st.cheat_column}", p)
        if st.cheat_column:
            hb = st.hull; fb = st.fuel; ab = st.ammo
            before, after = self.bar_choose(4, 0)
            p = self.shot("bar-fix")
            self.s.tap(K["SHIFT"]); self.s.frames(3)
            self.record("Options bar / Cheat", "Fix Damage",
                        "PASS" if after and after.hull >= before.hull and after.message else "FAIL",
                        f"hull {before.hull}->{after.hull} (max {after.hull_max}), message {after.message}", p)
            before, after = self.bar_choose(4, 1)
            p = self.shot("bar-reload")
            self.s.tap(K["SHIFT"]); self.s.frames(3)
            self.record("Options bar / Cheat", "Reload",
                        "PASS" if after and after.message == 4 else "FAIL",
                        f"fuel {before.fuel}->{after.fuel}, ammo {before.ammo}->{after.ammo}, chaff {after.chaff} flare {after.flare}, message {after.message} (want 4)", p)

        # Abort Mission: the debrief
        before, after = self.bar_choose(0, 3)
        db = self.until(lambda t: t.screen and t.screen_id == 5, 30)
        p = self.shot("bar-abort-debrief")
        self.record("Options bar / Game", "Abort Mission",
                    "PASS" if db and db.screen_id == 5 else "FAIL",
                    f"mission_end {after.mission_end if after else None}; screen {db.screen}:{db.screen_id} (want debrief 5)", p)
        self.s.tap(K["ESC"])
        back = self.until(lambda t: t.screen and t.screen_id == 0, 20)
        self.record("Flight", "Debrief, Esc", "PASS" if back and back.screen_id == 0 else "FAIL",
                    f"Esc leaves the debrief for screen {back.screen_id if back else None}", None)
        return True

    # --- runs -----------------------------------------------------------------
    def run_a(self):
        self.s = Session(self.release, self.out / "runA")
        try:
            if self.main_menu():
                st = self.begin_mission()
                row = self.mission_gate_and_briefing(st)
                fl = self.accept(row)
                self.record("Begin Mission", "Briefing: I accept this mission",
                            "PASS" if fl and fl.flying else "FAIL",
                            f"flight running: {fl.summary() if fl else None}", None)
                if fl and fl.flying:
                    self.flight()
        finally:
            self.s.close()

    def run_b(self):
        self.s = Session(self.release, self.out / "runB")
        try:
            self.boot_to_main()
            st = self.begin_mission()
            green = [i for i, c in enumerate(st.ink[:st.count]) if c == "g"] or [0]
            fl = self.accept(green[0])
            flying = fl is not None and fl.flying
            if self.bar_goto(0, 4) is None:
                raise RuntimeError("could not reach Exit to DOS in the bar")
            self.s.tap(K["RET"])
            ended = self.s.terminated()
            self.record("Options bar / Game", "Exit to DOS", "PASS" if flying and ended else "FAIL",
                        f"chosen in flight ({flying}); the program ended through GEMDOS: {ended}",
                        None)
        finally:
            self.s.close()

    def run_c(self):
        self.s = Session(self.release, self.out / "runC")
        try:
            self.boot_to_main()
            self.main_select(6)
            p = self.shot("main-exit")
            self.s.tap(K["RET"])
            ended = self.s.terminated()
            self.record("Main", "Exit to DOS", "PASS" if ended else "FAIL",
                        f"the program ended through GEMDOS: {ended}", p)
        finally:
            self.s.close()


def main():
    release, out = sys.argv[1], sys.argv[2]
    runs = sys.argv[3] if len(sys.argv) > 3 else "ABC"
    sw = Sweep(release, out)
    keep = {}
    for f in ("COMANCHE.NAM", "COMANCHE.MNU"):
        p = sw.release / f
        if p.exists():
            keep[f] = p.read_bytes()
    try:
        for r in runs:
            sw.note(f"=== run {r}")
            try:
                getattr(sw, f"run_{r.lower()}")()
            except Exception as e:
                sw.note(traceback.format_exc())
                sw.record(f"run {r}", "(harness)", "ERROR", repr(e), None)
            for f, b in keep.items():      # each run starts from the staged files
                (sw.release / f).write_bytes(b)
    finally:
        for f, b in keep.items():
            (sw.release / f).write_bytes(b)
    counts = {}
    for r in sw.results:
        counts[r["verdict"]] = counts.get(r["verdict"], 0) + 1
    sw.note(f"=== {counts}")


if __name__ == "__main__":
    main()
