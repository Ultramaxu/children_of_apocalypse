#!/usr/bin/env python3
"""Mutation testing for the mod's pure Lua (domain, app, lib).

Each mutant is the code with one small change (== to ~=, < to <=, and to
or, + to -, true to false, not dropped, a number off by one, ...). The specs
(lua5.1 tests/run.lua) should fail for each: the mutant is "killed". One
that survives is a change no spec notices: a missing spec, or a change that
makes no difference (an equivalent mutant; list it in
tools/mutation-ignore-lua.txt with the reason).

  python3 tools/mutate_lua.py                      every file
  python3 tools/mutate_lua.py COA/domain/Mood.lua  some files (paths under shared/)
  python3 tools/mutate_lua.py --jobs 8 --verbose

Works on copies of the code in temporary folders: the working tree is never
touched. Standard library only.
"""
from __future__ import annotations

import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LUA = Path("ChildrenOfApocalypse/42/media/lua")  # copied whole: some specs load client adapters
SHARED = LUA / "shared"
TARGETS = ["COA/domain", "COA/app", "COA/lib"]
IGNORE_FILE = ROOT / "tools" / "mutation-ignore-lua.txt"
TIMEOUT_S = 10


@dataclass(frozen=True)
class Mutant:
    file: str        # under shared/
    line: int        # 1-based
    col: int         # 0-based, in the line
    original: str    # the text replaced
    replacement: str

    def describe(self) -> str:
        return f"{self.original!r} -> {self.replacement!r}"


# --- Finding code (not strings, not comments) --------------------------------

def code_spans(lines: list[str]) -> list[list[tuple[int, int]]]:
    """For each line, the (start, end) spans that are code: strings and
    comments (also long ones, [[...]] and --[[...]]) left out."""
    spans: list[list[tuple[int, int]]] = []
    in_long = None  # the closing bracket of a long string/comment we are in
    for line in lines:
        out, i, start, n = [], 0, 0, len(line)
        while i < n:
            if in_long:
                j = line.find(in_long, i)
                if j < 0:
                    i = n
                    start = n
                    break
                i = j + len(in_long)
                start = i
                in_long = None
                continue
            ch = line[i]
            m = re.match(r"(--)?\[(=*)\[", line[i:])
            if m:
                if start < i:
                    out.append((start, i))
                in_long = "]" + m.group(2) + "]"
                i += len(m.group(0))
                continue
            if line.startswith("--", i):
                if start < i:
                    out.append((start, i))
                start = i = n
                break
            if ch in "\"'":
                if start < i:
                    out.append((start, i))
                j = i + 1
                while j < n and line[j] != ch:
                    j += 2 if line[j] == "\\" else 1
                i = start = j + 1
                continue
            i += 1
        if not in_long and start < n:
            out.append((start, n))
        spans.append(out)
    return spans


# --- Mutation operators ------------------------------------------------------

# (pattern, replacement) on code; patterns keep to whole operators/words.
OPERATORS = [
    (r"==", "~="),
    (r"~=", "=="),
    (r"<=", "<"),
    (r">=", ">"),
    (r"(?<![<>=~])<(?!=)", "<="),
    (r"(?<![<>=~-])>(?!=)", ">="),
    (r"\band\b", "or"),
    (r"\bor\b", "and"),
    (r"\bnot\s+", ""),
    (r"\btrue\b", "false"),
    (r"\bfalse\b", "true"),
    (r"(?<=[\w)\]}]\s)\+(?=\s)", "-"),      # binary + and -, spaced as in this code
    (r"(?<=[\w)\]}]\s)-(?=\s)", "+"),
    (r"(?<=[\w)\]}]\s)\*(?=\s)", "/"),
    (r"(?<=[\w)\]}]\s)/(?=\s)", "*"),
]

NUMBER = re.compile(r"(?<![\w.])(\d+(?:\.\d+)?)(?![\w.])")
# A number that is a whole value given a name (config, constants): tuned by
# hand and read by the specs from the code, so changing it proves nothing.
# Lines left alone: module boilerplate (COA = COA or {}), and error()'s level.
SKIP_LINE = re.compile(r"^\s*[\w.]+\s*=\s*[\w.]+\s+or\s+\{\}\s*$")
ERROR_LEVEL = re.compile(r"\berror\(")
NAMED_VALUE = re.compile(r"^\s*[\w.\[\]\"]+\s*=\s*-?\d+(?:\.\d+)?\s*,?\s*(--.*)?$")


# A template's settings (config = { ... }, Base.config = { ... }): tuned by hand, and the specs read
# them from there, so their numbers are left alone (the code using them is not).
CONFIG_START = re.compile(r"^\s*(?:\w+\.)?config\s*=\s*\{")


def mutants_of(file: str, text: str) -> list[Mutant]:
    lines = text.split("\n")
    out = []
    config_depth = 0  # > 0: inside a config table
    for no, (line, spans) in enumerate(zip(lines, code_spans(lines)), start=1):
        code_only = "".join(line[a:b] for a, b in spans)
        if config_depth == 0 and CONFIG_START.match(line):
            config_depth = code_only.count("{") - code_only.count("}")
            continue
        if config_depth > 0:
            config_depth += code_only.count("{") - code_only.count("}")
            continue
        if SKIP_LINE.match(line):
            continue
        for a, b in spans:
            code = line[a:b]
            for pattern, repl in OPERATORS:
                for m in re.finditer(pattern, code):
                    out.append(Mutant(file, no, a + m.start(), m.group(0), repl))
            if NAMED_VALUE.match(line) or ERROR_LEVEL.search(line):
                continue
            for m in NUMBER.finditer(code):
                value = m.group(1)
                bumped = str(int(value) + 1) if value.isdigit() else str(float(value) + 1)
                out.append(Mutant(file, no, a + m.start(), value, bumped))
    return out


def apply(text: str, m: Mutant) -> str:
    lines = text.split("\n")
    line = lines[m.line - 1]
    assert line[m.col:m.col + len(m.original)] == m.original, (m, line)
    lines[m.line - 1] = line[:m.col] + m.replacement + line[m.col + len(m.original):]
    return "\n".join(lines)


# --- Ignored (equivalent) mutants ----------------------------------------------

def ignore_key(m: Mutant, text: str) -> str:
    """file | the line, trimmed | the change: survives line moves."""
    return f"{m.file} | {text.split(chr(10))[m.line - 1].strip()} | {m.describe()}"


def load_ignored() -> set[str]:
    if not IGNORE_FILE.exists():
        return set()
    keys = set()
    for raw in IGNORE_FILE.read_text().splitlines():
        line = raw.split("  #", 1)[0].strip()  # "key  # why it makes no difference"
        if line and not line.startswith("#"):
            keys.add(line)
    return keys


# --- Running -------------------------------------------------------------------

class Sandbox:
    """A copy of the Lua code and specs to mutate one file at a time."""

    def __init__(self) -> None:
        self.dir = Path(tempfile.mkdtemp(prefix="coa-mutate-"))
        shutil.copytree(ROOT / LUA, self.dir / LUA)
        shutil.copytree(ROOT / "tests", self.dir / "tests")
        for shared in ("sidecar/src/coa_sidecar/schemas", "sidecar/tests/examples"):  # tests/protocol_test.lua
            shutil.copytree(ROOT / shared, self.dir / shared)
        models = LUA.parent / "models_X"
        (self.dir / models).symlink_to(ROOT / models)  # the specs check that the look's meshes exist
        r = subprocess.run(["lua5.1", "tests/run.lua"], cwd=self.dir, capture_output=True, text=True)
        if r.returncode != 0:  # else every mutant would look killed
            raise RuntimeError("the specs fail in the sandbox, before any mutant:\n" + r.stdout[-1500:])

    def run(self, file: str, text: str) -> bool:
        """Do the specs pass with this text for the file?"""
        path = self.dir / SHARED / file
        original = path.read_text()
        path.write_text(text)
        try:
            r = subprocess.run(["lua5.1", "tests/run.lua"], cwd=self.dir, capture_output=True, timeout=TIMEOUT_S)
            return r.returncode == 0
        except subprocess.TimeoutExpired:
            return False  # a mutant that hangs is caught too
        finally:
            path.write_text(original)

    def close(self) -> None:
        shutil.rmtree(self.dir, ignore_errors=True)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("files", nargs="*", help="files under shared/, e.g. COA/domain/Mood.lua (default: all)")
    parser.add_argument("--jobs", type=int, default=os.cpu_count() or 4)
    parser.add_argument("--verbose", action="store_true", help="list ignored survivors too")
    args = parser.parse_args()

    if args.files:
        files = args.files
    else:
        files = sorted(str(p.relative_to(ROOT / SHARED)) for t in TARGETS for p in (ROOT / SHARED / t).rglob("*.lua"))
    baseline = subprocess.run(["lua5.1", "tests/run.lua"], cwd=ROOT, capture_output=True, text=True)
    if baseline.returncode != 0:
        print("The specs fail without mutants: fix them first.\n" + baseline.stdout[-2000:])
        return 2

    texts = {f: (ROOT / SHARED / f).read_text() for f in files}
    mutants = [m for f in files for m in mutants_of(f, texts[f])]
    ignored = load_ignored()
    print(f"{len(mutants)} mutants in {len(files)} files, {args.jobs} jobs")

    pool = [Sandbox() for _ in range(args.jobs)]
    free = list(pool)
    import threading
    lock = threading.Lock()

    def check(m: Mutant) -> tuple[Mutant, bool]:
        with lock:
            box = free.pop()
        try:
            return m, box.run(m.file, apply(texts[m.file], m))
        finally:
            with lock:
                free.append(box)

    try:
        with ThreadPoolExecutor(args.jobs) as ex:
            results = list(ex.map(check, mutants))
    finally:
        for box in pool:
            box.close()

    per_file: dict[str, list[int]] = {}
    survivors, ignored_survivors = [], []
    for m, survived in results:
        counts = per_file.setdefault(m.file, [0, 0])
        counts[1] += 1
        if not survived:
            counts[0] += 1
        elif ignore_key(m, texts[m.file]) in ignored:
            counts[0] += 1  # equivalent: counts as killed
            ignored_survivors.append(m)
        else:
            survivors.append(m)

    print()
    for f, (killed, total) in sorted(per_file.items()):
        print(f"  {100 * killed / total:5.1f}%  {killed:4d}/{total:<4d} {f}")
    killed = sum(k for k, _ in per_file.values())
    print(f"\nscore {100 * killed / max(1, len(mutants)):.1f}% ({killed}/{len(mutants)} killed, "
          f"{len(ignored_survivors)} ignored as equivalent)")
    if survivors:
        print(f"\n{len(survivors)} survived:")
        for m in survivors:
            line = texts[m.file].split("\n")[m.line - 1].strip()
            print(f"  {m.file}:{m.line}  {m.describe():<18} | {line}")
            if args.verbose:
                print(f"      key: {ignore_key(m, texts[m.file])}")
    if args.verbose and ignored_survivors:
        print(f"\n{len(ignored_survivors)} ignored:")
        for m in ignored_survivors:
            print(f"  {m.file}:{m.line}  {m.describe()}")
    return 1 if survivors else 0


if __name__ == "__main__":
    sys.exit(main())
