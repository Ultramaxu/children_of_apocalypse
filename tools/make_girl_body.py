#!/usr/bin/env python3
"""Make the daughter's body mesh: the game's flat-chested male body with the
head of its female body. Needs numpy.

  python3 tools/make_girl_body.py      (PZ_DIR: the game's folder)

Only the head changes, blended into the neck by how much the head bone moves
each point. Faces and skin weights stay the male body's, so clothes, hair and
animations keep working. The two
bodies share their texture layout: each male head point goes to where the
female head has the same spot of the texture. Around the nose and mouth the
layouts differ a little and that puts points on the wrong side of an edge, so
those are paired by hand (FACE) and take the female texture spot as well. So
this mesh is for the FemaleBody skins only.

The female head is a little smaller: it is brought to the male head's size.
The skull stays the male one wherever hair covers it: she wears the male
body's hair, and the tight styles (the ponytail) are made to that skull. Any
other shape comes out through them.
"""
import os
import re
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
PZ = Path(os.environ.get("PZ_DIR", "/media/games/steamapps/common/ProjectZomboid/projectzomboid"))
SKINNED = PZ / "media/models_X/Skinned"
OUT = ROOT / "ChildrenOfApocalypse/42/media/models_X/Skinned/COA/GirlBody.x"
HEAD = "Bip01_Head"
TIGHTEST_HAIR = SKINNED / "Hair/M_Hair_PonyTail.x"
HAIR_REACH = .03  # hair farther out than this from the skull does not count as covering it
# Male point -> female points and their shares: x >= 0 half, the other is mirrored.
FACE = {
    206: {205: 1}, 279: {280: 1},                  # bridge of the nose
    267: {261: 1}, 280: {281: 1},
    263: {258: .75, 261: .25}, 264: {258: 1},      # nostril: two points here, one there
    275: {274: 1}, 274: {273: 1},                  # tip, and under it
    282: {291: 1}, 276: {282: 1}, 262: {257: 1},   # upper lip, corner of the mouth
    277: {276: 1}, 273: {279: 1}, 272: {271: 1},   # between the lips
    278: {278: 1}, 271: {270: 1},                  # lower lip
    226: {226: 1}, 224: {224: 1},                  # chin
}
NUM = r"-?[\d.]+(?:e-?\d+)?"


class Mesh:
    def __init__(self, path):
        self.text = path.read_text()
        self.points_span, self.points = self._vectors(r"\bMesh\s+\w*\s*\{\s*\d+;", 3)
        self.normals_span, self.normals = self._vectors(r"\bMeshNormals\s*\w*\s*\{\s*\d+;", 3)
        self.uv_span, self.uv = self._vectors(r"\bMeshTextureCoords\s*\w*\s*\{\s*\d+;", 2)
        start = self.points_span[1]
        body = self.text[start:self.text.index("MeshNormals", start)]
        self.faces = np.array([[int(i) for i in f.split(",")] for f in re.findall(r"\b3;\s*(\d+,\s*\d+,\s*\d+);", body)])
        self.head = np.zeros(len(self.points))
        for bone, n, rest in re.findall(r'SkinWeights\s*\{\s*"(\w+)";\s*(\d+);(.*?)\}', self.text, re.S):
            if bone == HEAD:
                q = [float(x) for x in re.findall(NUM, rest)]
                self.head[[int(i) for i in q[:int(n)]]] = q[int(n):2 * int(n)]

    def _vectors(self, header, width):
        """The list after header: its place in the text, and its values."""
        start = re.search(header, self.text).end()
        end = self.text.index(";;", start) + 2
        rows = re.findall(r"\s*".join([rf"({NUM});"] * width), self.text[start:end])
        return (start, end), np.array(rows, dtype=float)

    def write(self, path):
        def block(rows):
            return "\n" + ",\n".join("   " + "".join(f"{x:.6f};" for x in r) for r in rows) + ";"
        text = self.text
        for (start, end), rows in sorted([(self.points_span, self.points), (self.normals_span, self.normals),
                                          (self.uv_span, self.uv)], key=lambda b: b[0], reverse=True):
            text = text[:start] + block(rows) + text[end:]
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)


def nearest_in_triangle(p, a, b, c):
    """Weights of the point of triangle abc nearest to p, in 2D."""
    m = np.array([[b[0] - a[0], c[0] - a[0]], [b[1] - a[1], c[1] - a[1]]])
    if abs(np.linalg.det(m)) > 1e-12:
        u, v = np.linalg.solve(m, p - a)
        if u >= 0 and v >= 0 and u + v <= 1:
            return np.array([1 - u - v, u, v])
    best = None
    for i, j, (s, e) in ((0, 1, (a, b)), (1, 2, (b, c)), (2, 0, (c, a))):
        d = e - s
        t = np.clip((p - s) @ d / max(d @ d, 1e-12), 0, 1)
        w = np.zeros(3)
        w[i], w[j] = 1 - t, t
        dist = np.linalg.norm(s + t * d - p)
        if best is None or dist < best[0]:
            best = (dist, w)
    return best[1]


def same_spot(points):
    """Groups of points at one place (doubled along texture seams)."""
    groups = {}
    for i, p in enumerate(points):
        groups.setdefault(tuple(np.round(p, 5)), []).append(i)
    return list(groups.values())


def way_out(origin, direction, mesh):
    """Distances from origin along direction to the mesh's surfaces."""
    a, b, c = (mesh.points[mesh.faces[:, k]] for k in range(3))
    e1, e2 = b - a, c - a
    p = np.cross(direction, e2)
    det = (e1 * p).sum(1)
    hit = np.abs(det) > 1e-14
    inv = np.where(hit, 1 / np.where(hit, det, 1), 0)
    t = origin - a
    u = (t * p).sum(1) * inv
    q = np.cross(t, e1)
    v = (q @ direction) * inv
    d = (e2 * q).sum(1) * inv
    return d[hit & (u >= 0) & (v >= 0) & (u + v <= 1) & (d > 0)]


def under_hair(points, hair):
    """Which points have this hair over them, seen from inside the skull."""
    centre = np.array([0, .91, .025])
    covered = np.zeros(len(points), dtype=bool)
    for i, p in enumerate(points):
        far = np.linalg.norm(p - centre)
        out = way_out(centre, (p - centre) / far, hair)
        covered[i] = bool(((out > far - .006) & (out < far + HAIR_REACH)).any())  # .006: vanilla skin already shows a bit
    return covered


def main():
    male, female = Mesh(SKINNED / "MaleBody.x"), Mesh(SKINNED / "FemaleBody.x")
    groups = same_spot(male.points)

    # The female head at the male head's size, in its place.
    m, f = male.points[male.head > .5], female.points[female.head > .5]
    size = np.mean((m.max(0) - m.min(0)) / (f.max(0) - f.min(0)))
    anchor_m = np.array([0, m[:, 1].max(), m[:, 2].max()])  # top and back, where hair sits (the face is at -z)
    anchor_f = np.array([0, f[:, 1].max(), f[:, 2].max()])
    head = (female.points - anchor_f) * size + anchor_m
    print(f"female head scaled {size:.3f}")

    tris = [t for t in female.faces if female.head[t].max() > 0]
    target, off = male.points.copy(), []
    for i in np.flatnonzero(male.head > 0):
        best = None
        for t in tris:
            w = nearest_in_triangle(male.uv[i], *female.uv[t])
            spot = w @ head[t]
            # same texture spot first; the left and right halves may share it, so also near in space
            cost = np.linalg.norm(w @ female.uv[t] - male.uv[i]) * 4 + np.linalg.norm(spot - male.points[i])
            if best is None or cost < best[0]:
                best = (cost, spot, np.linalg.norm(w @ female.uv[t] - male.uv[i]))
        target[i] = best[1]
        off.append(best[2])
    print(f"{len(off)} points, texture mismatch up to {max(off):.4f}")
    mirror = np.array([-1, 1, 1])
    for i, shares in FACE.items():
        spot = sum(share * head[j] for j, share in shares.items())
        uv = sum(share * female.uv[j] for j, share in shares.items())
        for g in groups:
            if np.allclose(male.points[g[0]], male.points[i], atol=1e-4):
                target[g], male.uv[g] = spot, uv
            elif np.allclose(male.points[g[0]], male.points[i] * mirror, atol=1e-4):
                target[g], male.uv[g] = spot * mirror, uv * [-1, 1] + [1, 0]
    for g in groups:
        target[g] = target[g].mean(0)

    skull = under_hair(male.points, Mesh(TIGHTEST_HAIR)) & (male.head > 0)
    for g in groups:
        skull[g] = skull[g].any()
    target[skull] = male.points[skull]
    print(f"{skull.sum()} points under the hair kept")

    points = male.points + male.head[:, None] * (target - male.points)
    for g in groups:
        points[g] = points[g].mean(0)

    normals = np.zeros_like(points)
    old = np.zeros_like(points)
    for t in male.faces:
        for out, p in ((normals, points), (old, male.points)):
            out[t] += np.cross(p[t[1]] - p[t[0]], p[t[2]] - p[t[0]])
    if (old * male.normals).sum() < 0:  # which way the file winds its faces
        normals = -normals
    for g in groups:
        normals[g] = normals[g].sum(0)
    normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-9)
    moved = male.head[:, None]
    normals = male.normals * (1 - moved) + normals * moved
    male.normals = normals / np.linalg.norm(normals, axis=1, keepdims=True)
    male.points = points
    male.write(OUT)
    print(f"wrote {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
