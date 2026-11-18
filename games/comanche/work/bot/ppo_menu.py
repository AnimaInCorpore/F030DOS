#!/usr/bin/env python3
"""PPO exploration of the menus for picture shifts.

N/A - target harness. A Gymnasium environment over fsession.Session: the
agent presses keys (menu keys, plus fire, climb, forward and lock so that it
can provoke what happens in flight), and is rewarded for reaching new menu
states and, much more, for a published frame that is a horizontal shift of
the frame before it while a menu is up (a list screen, or the options bar,
which holds the flight still). Every such frame pair is saved with the
actions and state that led to it.

    build/ppo-venv/Scripts/python work/bot/ppo_menu.py <release/68060> <out> [steps]

Install once (CPU torch, versions as STEArcade's engine/ppo-requirements.txt):
    python -m venv build/ppo-venv
    build/ppo-venv/Scripts/python -m pip install torch==2.8.0 \
        --index-url https://download.pytorch.org/whl/cpu
    build/ppo-venv/Scripts/python -m pip install stable-baselines3==2.9.0 gymnasium==1.2.3

The detector measures pixels and assumes no mechanism: a pair counts when
some dx != 0 in -6..6 makes at least 90% of the sampled interior agree and
dx = 0 does not.
"""
import collections, json, pathlib, struct, sys, time

import numpy as np
import gymnasium as gym
from gymnasium import spaces

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from fsession import Session, K

KEYS = [("ESC", 0x01), ("RET", 0x1C), ("UP", 0x48), ("DOWN", 0x50), ("LEFT", 0x4B),
        ("RIGHT", 0x4D), ("SPACE", 0x39), ("SHIFT", 0x2A), ("E", 0x12), ("KP8", 0x68),
        ("TAB", 0x0F), ("WAIT", None)]
OBS = 40


class MenuEnv(gym.Env):
    metadata = {}

    def __init__(self, release, out, episode=64):
        self.release, self.out = pathlib.Path(release), pathlib.Path(out)
        self.out.mkdir(parents=True, exist_ok=True)
        self.finds = self.out / "finds"
        self.finds.mkdir(exist_ok=True)
        self.episode = episode
        self.action_space = spaces.Discrete(len(KEYS))
        self.observation_space = spaces.Box(-1.0, 1.0, (OBS,), np.float32)
        self.visits = collections.Counter()
        self.s = None
        self.sessions = 0
        self.prev = None
        self.history = collections.deque(maxlen=12)
        self.log = open(self.out / "ppo.log", "a", encoding="utf-8")
        self.events = []
        self.total_steps = 0

    # --- session -------------------------------------------------------------
    def _start(self):
        if self.s:
            self.s.close()
        self.sessions += 1
        self.s = Session(self.release, self.out / f"session{self.sessions:03d}")
        self.prev = None

    def _frame(self):
        s, o = self.s, self.s.out
        p1, p2 = o / "p1.bin", o / "p2.bin"
        if not s.run([f"savebin {p1} display_screen 4", f"savebin {p2} work_screen 4"]):
            return None
        bufs = sorted({struct.unpack(">I", p1.read_bytes())[0], struct.unpack(">I", p2.read_bytes())[0]})
        lines = [f"savebin {o}/pub.bin display_screen 4"] + [f"savebin {o}/b{a:x}.bin ${a:x} $25800" for a in bufs]
        if not s.run(lines, channel=s.shotcmd, timeout=10):
            return None
        a = struct.unpack(">I", (o / "pub.bin").read_bytes())[0]
        return np.frombuffer((o / f"b{a:x}.bin").read_bytes(), dtype=">u2").reshape(240, 320)

    @staticmethod
    def _shift(a, b):
        """(dx, share) of the best horizontal match of b against a, or None."""
        ys = slice(8, 232, 2)
        shares = {}
        for dx in range(-6, 7):
            xa = slice(8 - dx, 312 - dx)
            shares[dx] = float(np.mean(b[ys, 8:312] == a[ys, xa]))
        best = max(shares, key=shares.get)
        if best != 0 and shares[best] >= 0.90 and shares[0] < 0.90:
            return best, shares[best], shares[0]
        return None

    def _obs(self, st):
        v = np.zeros(OBS, np.float32)
        if st is None:
            return v
        v[0] = 1.0 if st.screen else 0.0
        if st.screen and 0 <= st.screen_id < 10:
            v[1 + st.screen_id] = 1.0
        v[11] = 1.0 if st.menu else 0.0
        v[12] = st.menu_col / 4.0
        v[13] = st.menu_row / 15.0
        v[14] = min(st.message, 4) / 4.0
        v[15] = 1.0 if st.attract else 0.0
        v[16] = 1.0 if st.demo else 0.0
        v[17] = 1.0 if st.flying else 0.0
        v[18] = st.sel / 10.0
        v[19] = 1.0 if st.cheat_column else 0.0
        for i, ch in enumerate(st.settings[:11]):
            v[20 + i] = (ord(ch) - 0x40) / 0x40
        v[31] = max(min(st.hull / 30.0, 1.0), -1.0)
        v[32] = st.alt / 255.0
        v[33] = max(min(st.fwd / 2.0 ** 24, 1.0), -1.0)
        v[34] = 1.0 if st.mission_end else 0.0
        return v

    def _key(self, st):
        if st is None:
            return ("dead",)
        if st.screen:
            return ("screen", st.screen_id, st.sel)
        if st.menu:
            return ("bar", st.menu_col, st.menu_row, st.message, st.cheat_column)
        return ("flight" if st.flying else "other", st.attract, st.demo)

    # --- gym ------------------------------------------------------------------
    def reset(self, seed=None, options=None):
        super().reset(seed=seed)
        if self.s is None or not self.s.alive() or self.s.terminated(timeout=0):
            self._start()
        self.steps = 0
        st = self.s.state()
        if st is None:
            self._start()
            st = self.s.state()
        self.prev = self._frame()
        return self._obs(st), {}

    def step(self, action):
        name, code = KEYS[int(action)]
        s = self.s
        if code is None:
            s.frames(10)
        else:
            s.tap(code)
        self.history.append(name)
        self.steps += 1
        self.total_steps += 1
        st = s.state()
        frame = self._frame() if st is not None else None
        reward = -0.01
        k = self._key(st)
        self.visits[k] += 1
        reward += 0.3 / np.sqrt(self.visits[k])
        menu_up = st is not None and (st.screen or st.menu)
        if frame is not None and self.prev is not None and menu_up:
            found = self._shift(self.prev, frame)
            if found:
                dx, share, share0 = found
                reward += 5.0
                tag = f"{self.total_steps:06d}"
                np.asarray(self.prev).astype(">u2").tofile(self.finds / f"{tag}-a.bin")
                np.asarray(frame).astype(">u2").tofile(self.finds / f"{tag}-b.bin")
                ev = dict(step=self.total_steps, dx=dx, share=round(share, 3), share0=round(share0, 3),
                          state=str(k), actions=list(self.history),
                          screen=st.screen_id if st.screen else None, menu=st.menu,
                          col=st.menu_col, row=st.menu_row, message=st.message,
                          hull=st.hull, settings=st.settings)
                self.events.append(ev)
                self.log.write(json.dumps(ev) + "\n")
                self.log.flush()
                print("SHIFT", json.dumps(ev), flush=True)
        self.prev = frame
        dead = st is None or not s.alive()
        if dead:
            reward -= 1.0
        terminated = dead
        truncated = self.steps >= self.episode
        return self._obs(st), float(reward), terminated, truncated, {}

    def close(self):
        if self.s:
            self.s.close()


def main():
    from stable_baselines3 import PPO
    release, out = sys.argv[1], sys.argv[2]
    steps = int(sys.argv[3]) if len(sys.argv) > 3 else 2048
    env = MenuEnv(release, out)
    try:
        model = PPO("MlpPolicy", env, n_steps=256, batch_size=64, n_epochs=4, gamma=0.95,
                    ent_coef=0.02, seed=20261019, device="cpu", verbose=0)
        t0 = time.time()
        model.learn(total_timesteps=steps)
        model.save(str(pathlib.Path(out) / "ppo_menu"))
        summary = dict(steps=env.total_steps, sessions=env.sessions, seconds=round(time.time() - t0),
                       states=len(env.visits), shifts=len(env.events),
                       by_state=collections.Counter(e["state"] for e in env.events).most_common(20))
        json.dump(summary, open(pathlib.Path(out) / "summary.json", "w"), indent=1)
        print("SUMMARY", json.dumps(summary), flush=True)
    finally:
        env.close()


if __name__ == "__main__":
    main()
