#!/usr/bin/env python3
"""Makes the clips of the child crying, and being comforted (media/anims_X/Bob/Bob_COA_*.x).

The game has none: nobody cries in it, or hugs anybody. Each is the game's own idle clip
(Bob_Idle.x) with other arms, and a lean: where the wrists, elbows and fingertips
go is given here, and the arms are turned to get there.

  python3 tools/make_comfort_clips.py              write them (needs numpy; PZ_DIR: the game)
  python3 tools/make_comfort_clips.py --draw F.png  and draw them, both of them in each (matplotlib)

  Cry      the child's hands over the face, sobbing
  Hug      the grown-up's: around the child's back, one hand patting it
  HugBack  the child's: around the grown-up's waist
  Pat      a hand on the child's head
  Tears    a hand to the child's face

Lengths are the skeleton's: a grown-up is 0.95 tall, and 1 is 1.5 tiles. The child is
the same skeleton at 0.78 (COA/domain/ChildBody). They stand HUG_GAP tiles apart
(COA_Comfort.lua).
"""
from __future__ import annotations

import argparse
import math
import os
import re
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "ChildrenOfApocalypse/42/media/anims_X/Bob"
GAME = Path(os.environ.get("PZ_DIR", "/media/games/steamapps/common/ProjectZomboid/projectzomboid"))
IDLE = GAME / "media/anims_X/Bob/Bob_Idle.x"
TICKS = 9600  # 2 seconds, then over again
CHILD, TILES, HUG_GAP = 0.78, 1.5, 0.30

NUMBER = r"-?\d+\.?\d*(?:[eE][-+]?\d+)?"
ROTATION, POSITION = 0, 2  # the kinds of AnimationKey


def turned(q) -> np.ndarray:
    """The rotation of a clip's quaternion (w, x, y, z), for row vectors."""
    w, x, y, z = q
    return np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - w * z), 2 * (x * z + w * y)],
                     [2 * (x * y + w * z), 1 - 2 * (x * x + z * z), 2 * (y * z - w * x)],
                     [2 * (x * z - w * y), 2 * (y * z + w * x), 1 - 2 * (x * x + y * y)]])


def quaternion(m: np.ndarray) -> np.ndarray:
    """The other way round: the eigenvector way, which has no special cases."""
    a = m
    k = np.array([[a[0, 0] + a[1, 1] + a[2, 2], a[2, 1] - a[1, 2], a[0, 2] - a[2, 0], a[1, 0] - a[0, 1]],
                  [a[2, 1] - a[1, 2], a[0, 0] - a[1, 1] - a[2, 2], a[0, 1] + a[1, 0], a[0, 2] + a[2, 0]],
                  [a[0, 2] - a[2, 0], a[0, 1] + a[1, 0], a[1, 1] - a[0, 0] - a[2, 2], a[1, 2] + a[2, 1]],
                  [a[1, 0] - a[0, 1], a[0, 2] + a[2, 0], a[1, 2] + a[2, 1], a[2, 2] - a[0, 0] - a[1, 1]]])
    q = np.linalg.eigh(k)[1][:, -1]
    assert np.abs(turned(q) - m).max() < 1e-4
    return q


class Clip:
    """A clip's skeleton, and how it stands at the clip's start."""

    def __init__(self, path: Path):
        with open(path, encoding="latin-1", newline="") as f:
            self.text = f.read()
        self.parent, self.at, self.turn = {}, {}, {}
        start = self.text.index("\nFrame ")
        self.split = self.text.index("AnimationSet ", start)
        stack: list[str | None] = []
        for m in re.finditer(r"\bFrame\s+(\S+)\s*\{|FrameTransformMatrix\s*\{([^}]*)\}|\{|\}", self.text[start:self.split]):
            if m.group(1):
                self.parent[m.group(1)] = next((s for s in reversed(stack) if s), None)
                stack.append(m.group(1))
            elif m.group(2):
                v = np.array([float(x) for x in re.findall(NUMBER, m.group(2))][:16]).reshape(4, 4)
                self.turn[stack[-1]], self.at[stack[-1]] = v[:3, :3], v[3, :3]
            elif m.group(0) == "{":
                stack.append(None)
            elif stack:
                stack.pop()
        for part in self.parts()[1:]:
            for kind, first in re.findall(r"AnimationKey[^{]*\{\s*(\d+)\s*;\s*\d+\s*;\s*\d+\s*;\s*\d+\s*;([^;]*);;", part):
                v = [float(x) for x in re.findall(NUMBER, first)]
                if int(kind) == ROTATION:
                    self.turn[self.bone(part)] = turned(v)
                elif int(kind) == POSITION:
                    self.at[self.bone(part)] = np.array(v)

    def parts(self) -> list[str]:
        """What comes before the first bone's animation, then each of them."""
        return re.split(r"(?=\bAnimation\s*\{)", self.text[self.split:])

    @staticmethod
    def bone(part: str) -> str:
        return re.search(r"\{\s*(\w+)\s*\}", part).group(1)

    def stand(self, turns: dict) -> dict:
        """Where each bone is, and how it is turned, with those turns in place of the clip's."""
        world: dict = {}
        for bone, parent in self.parent.items():
            turn, at = turns.get(bone, self.turn.get(bone, np.eye(3))), self.at.get(bone, np.zeros(3))
            if parent:
                up, base = world[parent]
                turn, at = turn @ up, at @ up + base
            world[bone] = (turn, at)
        return world


def least_turn(a: np.ndarray, b: np.ndarray) -> np.ndarray:
    a, b = a / np.linalg.norm(a), b / np.linalg.norm(b)
    v = np.cross(a, b)
    k = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])
    return (np.eye(3) + k + k @ k / (1 + a @ b)).T


def forward(degrees: float) -> np.ndarray:
    c, s = math.cos(math.radians(-degrees)), math.sin(math.radians(-degrees))
    return np.array([[1, 0, 0], [0, c, s], [0, -s, c]])


def pose(clip: Clip, lean: float, nod: float, **arms) -> dict:
    """Turns of the bones. lean, nod: degrees forward. arms: L and R, each (wrist,
    elbow, fingertips) as (out from the middle, up, forward); one left out hangs as it did."""
    turns: dict = {}

    def turn(bone, by):
        world = clip.stand(turns)
        turns[bone] = world[bone][0] @ by @ np.linalg.inv(world[clip.parent[bone]][0])

    turn("Bip01_Spine1", forward(lean))
    turn("Bip01_Neck", forward(nod))
    for side, spots in arms.items():
        s = 1 if side == "L" else -1
        wrist, elbow, tip = (np.array([s * out, up, -ahead]) for out, up, ahead in spots)
        upper, fore, hand, finger = (f"Bip01_{side}_{b}" for b in ("UpperArm", "Forearm", "Hand", "Finger1Nub"))
        now = clip.stand(turns)
        shoulder = now[upper][1]
        a, b = np.linalg.norm(now[fore][1] - shoulder), np.linalg.norm(now[hand][1] - now[fore][1])
        way = wrist - shoulder
        far = min(np.linalg.norm(way), (a + b) * 0.995)
        way = way / np.linalg.norm(way)
        along = (a * a - b * b + far * far) / (2 * far)
        out = (elbow - shoulder) - way * ((elbow - shoulder) @ way)
        bend = shoulder + way * along + out / np.linalg.norm(out) * math.sqrt(a * a - along * along)
        for bone, end, goal in ((upper, fore, bend), (fore, hand, shoulder + way * far), (hand, finger, tip)):
            now = clip.stand(turns)
            turn(bone, least_turn(now[end][1] - now[bone][1], goal - now[bone][1]))
    return turns


def write(clip: Clip, name: str, poses: list[dict]) -> Path:
    """The clip, going through these poses."""
    parts = clip.parts()
    last = max(int(t) for t in re.findall(r"(\d+)\s*;\s*[34]\s*;", clip.text[clip.split:]))
    out = [parts[0].replace("Bob_Idle", name)]
    for part in parts[1:]:
        bone = clip.bone(part)
        part = re.sub(rf"\b{last}(?=\s*;\s*[34]\s*;)", str(TICKS), part)
        if bone in poses[0]:
            rows, before = [], None
            for i, p in enumerate(poses):
                q = quaternion(p[bone])
                if q @ (before if before is not None else np.array([1, 0, 0, 0])) < 0:
                    q = -q  # the same turn, on the near side of the one before
                before = q
                rows.append(f"   {TICKS * i // (len(poses) - 1)};4;{','.join(f'{v:.6f}' for v in q)};;")
            keys = f"AnimationKey R {{\r\n   {ROTATION};\r\n   {len(rows)};\r\n" + ",\r\n".join(rows) + ";\r\n  }"
            part, n = re.subn(r"AnimationKey R \{[^}]*\}", keys, part)
            assert n == 1, bone
        out.append(part)
    path = OUT / f"{name}.x"
    with open(path, "w", encoding="latin-1", newline="") as f:
        f.write(clip.text[:clip.split] + "".join(out))
    return path


def clips(clip: Clip) -> dict[str, list[dict]]:
    def hug(up):  # one hand still, the other patting
        return pose(clip, 16, 14, L=((.135, .53, .165), (.27, .60, .06), (.025, .475, .25)),
                    R=((.135, .555 + up, .16), (.27, .60, .06), (.015, .51 + up, .25)))

    def hug_back(up):
        return pose(clip, 6, -4, L=((.085, .66, .22), (.24, .62, .10), (-.03, .66, .29)),
                    R=((.085, .62 + up, .22), (.24, .62, .10), (-.03, .62 + up, .29)))

    def cry(sob):
        return pose(clip, 10 + sob, 20, **{side: ((.055, .755, .13), (.13, .62, .13), (.015, .86, .135)) for side in "LR"})

    hanging = ((.135, .49, .03), (.15, .62, -.05), (.125, .36, .04))  # the arm with nothing to do

    def pat(out):
        return pose(clip, 6, 16, L=hanging, R=((.03 + out, .80, .25), (.22, .68, .10), (.0 + out, .75, .36)))

    def tears(out):
        return pose(clip, 10, 16, L=hanging, R=((.05 + out, .66, .24), (.22, .60, .08), (.0 + out, .69, .35)))

    return {"Bob_COA_Cry": [cry(s) for s in (0, 4, 0, 4, 1, 5, 0)],
            "Bob_COA_Hug": [hug(u) for u in (0, .025, 0, .025, 0)],
            "Bob_COA_HugBack": [hug_back(u) for u in (0, .008, 0)],
            "Bob_COA_Pat": [pat(o) for o in (0, .04, -.03, .04, 0)],
            "Bob_COA_Tears": [tears(o) for o in (0, .03, 0, .03, 0)]}


def check_hug(grown_up: Path, child: Path) -> None:
    """The grown-up's hands are on the child's back: any higher, they are at the throat."""
    big, small = Clip(grown_up).stand({}), Clip(child).stand({})

    def at(bone):
        return small[f"Bip01_{bone}"][1] * TILES * CHILD

    back = HUG_GAP - at("Spine1")[2]  # how far ahead of the grown-up
    for side in "LR":
        wrist, tip = (big[f"Bip01_{side}_{b}"][1] * TILES for b in ("Hand", "Finger1Nub"))
        assert at("Spine")[1] < tip[1] < at("Spine1")[1] + .03, f"{side}: fingers {tip[1]:.2f} high"
        assert wrist[1] < at("L_UpperArm")[1] - .02, f"{side}: wrist {wrist[1]:.2f} high"
        assert abs(wrist[0]) > at("L_UpperArm")[0] + .04, f"{side}: wrist through the arm"
        assert -tip[2] > back + .04, f"{side}: fingers {-tip[2]:.2f} ahead, the back is at {back:.2f}"


BONES = [("Pelvis", "Spine"), ("Spine", "Spine1"), ("Spine1", "Neck"), ("Neck", "Head"), ("Head", "HeadNub")] + [
    (f"{s}_{a}", f"{s}_{b}") for s in "LR" for a, b in
    (("Clavicle", "UpperArm"), ("UpperArm", "Forearm"), ("Forearm", "Hand"), ("Hand", "Finger1"),
     ("Finger1", "Finger1Nub"), ("Thigh", "Calf"), ("Calf", "Foot"), ("Foot", "Toe0"))]


def draw(pairs: list[tuple[Path, Path, float]], path: str) -> None:
    """Each grown-up's clip (blue) with the child's (orange), that far apart, in tiles: from the side, and in front."""
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    _, axes = plt.subplots(2, len(pairs), figsize=(4 * len(pairs), 9), squeeze=False)
    for (grown_up, child, gap), column in zip(pairs, axes.T):
        for source, size, face, away, color in ((grown_up, TILES, 1, 0, "tab:blue"), (child, TILES * CHILD, -1, -gap, "tab:orange")):
            at = {n: p * size * np.array([face, 1, face]) + [0, 0, away] for n, (_, p) in Clip(source).stand({}).items()}
            for axis, across in zip(column, (2, 0)):
                for a, b in BONES:
                    p, q = at[f"Bip01_{a}"], at[f"Bip01_{b}"]
                    axis.plot([p[across], q[across]], [p[1], q[1]], color=color, lw=4, alpha=.6 if "R_" in a else 1)
                head = (at["Bip01_Head"] + at["Bip01_HeadNub"]) / 2
                axis.add_patch(plt.Circle((head[across], head[1]), .11 * size, fill=False, color=color))
                axis.set_aspect("equal")
        column[0].set_title(grown_up.stem)
    plt.tight_layout()
    plt.savefig(path, dpi=60)


def main() -> None:
    args = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    args.add_argument("--draw", metavar="PNG")
    options = args.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    idle = Clip(IDLE)
    made = {name: write(idle, name, poses) for name, poses in clips(idle).items()}
    for path in made.values():
        print(path.relative_to(ROOT), path.stat().st_size)
    check_hug(made["Bob_COA_Hug"], made["Bob_COA_HugBack"])
    if options.draw:
        draw([(made["Bob_COA_Hug"], made["Bob_COA_HugBack"], HUG_GAP), (made["Bob_COA_Pat"], IDLE, .5),
              (made["Bob_COA_Tears"], made["Bob_COA_Cry"], .5)], options.draw)


if __name__ == "__main__":
    main()
