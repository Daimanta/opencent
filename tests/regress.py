#!/usr/bin/env python3
"""Regression tests: runs every scenario in scenarios.txt with the headless build and compares
the hashes of all frames and all audio with expected.txt.

    python tests/regress.py HEADLESS_BINARY GAME_DIR            compare (exit status 1 on any difference)
    python tests/regress.py HEADLESS_BINARY GAME_DIR --update   record new expected hashes
    python tests/regress.py HEADLESS_BINARY GAME_DIR --frames   compare the frames only

The audio is bit-exact in every build (the synthesiser does its own sin/exp2 in a fixed
operation order), so all builds must match expected.txt exactly.

Runs on Linux, macOS and Windows (Python 3.8 or later, standard library only).
"""

import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent


def parse_scenarios(path):
    """The scenarios: (name, ticks, extra env dict, argument list, events) per line."""
    scenarios = []
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        fields = [f.strip() for f in line.split("|", 4)]
        fields += [""] * (5 - len(fields))
        name, ticks, env, args, events = fields
        if not name:
            continue
        extra = dict(kv.split("=", 1) for kv in env.split())
        scenarios.append((name, ticks, extra, args.split(), events))
    return scenarios


def link_game(src, dst):
    """Puts the game files into dst, but not the saves (N.CSV): their names show in the save
    menus, and a test that saves must never write through a link into the real game folder.
    The first scenario (setup) plays a new game and saves it as 8.CSV for the others. Links the
    files where the system allows it (on Windows that needs Developer Mode or admin rights) and
    copies them otherwise."""
    dst.mkdir()
    can_link = True
    for f in sorted(src.iterdir()):
        if f.suffix.lower() == ".csv":
            continue
        target = dst / f.name
        if can_link:
            try:
                os.symlink(f, target, target_is_directory=f.is_dir())
                continue
            except OSError:
                can_link = False
        if f.is_dir():
            shutil.copytree(f, target)
        else:
            shutil.copy2(f, target)


def run(binary, game, tmp, scenario):
    """Runs one scenario; returns the last line the headless build prints (the hashes)."""
    name, ticks, extra, args, events = scenario
    env = dict(os.environ)
    env.update({"CENT_SEED": "1", "CENT_EXIT_AT": ticks, "CENT_EVENTS": events})
    env.update(extra)
    proc = subprocess.run([str(binary), str(game), *args], cwd=tmp, env=env,
                          stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    lines = proc.stdout.decode("utf-8", "replace").splitlines()
    return lines[-1].strip() if lines else ""


def read_expected(path):
    expected = {}
    if path.exists():
        for line in path.read_text(encoding="utf-8").splitlines():
            name, _, rest = line.partition(" ")
            if name:
                expected[name] = rest
    return expected


def strip_audio(s):
    return re.sub(r" audio [0-9a-f]*", "", s)


def main():
    ap = argparse.ArgumentParser(description="OpenCent regression tests")
    ap.add_argument("binary", help="the headless build (opencent-headless)")
    ap.add_argument("game_dir", help="folder with the original game files")
    mode = ap.add_mutually_exclusive_group()
    mode.add_argument("--update", action="store_true", help="record new expected hashes")
    mode.add_argument("--frames", action="store_true", help="compare the frames only")
    ap.add_argument("--only", nargs="+", metavar="NAME",
                    help="run only these scenarios (setup runs too when one loads its save)")
    opts = ap.parse_args()

    binary = Path(opts.binary).resolve()
    if not binary.is_file() and binary.with_suffix(".exe").is_file():
        binary = binary.with_suffix(".exe")
    if not binary.is_file():
        sys.exit(f"no such program: {opts.binary}")
    game_src = Path(opts.game_dir).resolve()
    if not game_src.is_dir():
        sys.exit(f"no such folder: {opts.game_dir}")

    scenarios = parse_scenarios(HERE / "scenarios.txt")
    if opts.only:
        if opts.update:
            sys.exit("--only and --update together would drop the other scenarios")
        wanted = set(opts.only)
        if any("--load" in s[3] for s in scenarios if s[0] in wanted):
            wanted.add("setup")
        unknown = wanted - {s[0] for s in scenarios}
        if unknown:
            sys.exit("unknown scenario: " + ", ".join(sorted(unknown)))
        scenarios = [s for s in scenarios if s[0] in wanted]

    with tempfile.TemporaryDirectory() as tmpname:
        tmp = Path(tmpname)
        game = tmp / "game"
        link_game(game_src, game)
        actual = []
        for sc in scenarios:
            actual.append((sc[0], run(binary, game, tmp, sc)))

    if opts.update:
        text = "".join(f"{name} {res}\n" for name, res in actual)
        (HERE / "expected.txt").write_text(text, encoding="utf-8", newline="\n")
        sys.stdout.write(text)
        return 0

    expected = read_expected(HERE / "expected.txt")
    fail = 0
    for name, res in actual:
        exp = expected.get(name, "")
        if opts.frames:
            res, exp = strip_audio(res), strip_audio(exp)
        if res == exp:
            print(f"ok   {name}")
        else:
            print(f"FAIL {name}")
            print(f"     got      {res}")
            print(f"     expected {exp}")
            fail = 1
    return fail


if __name__ == "__main__":
    sys.exit(main())
