#!/usr/bin/env python3
"""scan_trailing_and.py v2 — classify `[[ cond ]] && cmd` sites.

DANGEROUS: the site lies on the function's exit path (every line from the hit
to the enclosing function's closing brace is a block closer/comment/blank) —
the function returns the test's rc=1 when the last iteration's condition is
false, killing bare callers under set -e.

SAFE: a real statement executes after the site before the function closes
(return/printf/assignment), so the loop's rc never becomes the function's rc.
"""
import re
import sys
from pathlib import Path

ROOT = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("/home/z/my-project/AstraBash")
DIRS = ["modules", "runtime", "bin"]
PATTERN = re.compile(r"^\s*\[\[.*\]\]\s*&&\s*\S")
FUNC_DEF = re.compile(r"^(?:function\s+)?([A-Za-z_][A-Za-z0-9_:]*)\s*\(\)\s*\{")
CLOSERS = ("done", "fi", "}", "else", "elif", ";;", "esac", "*)")
FUNC_CLOSE = re.compile(r"^\}")

hits = []
for d in DIRS:
    base = ROOT / d
    if not base.exists():
        continue
    for f in sorted(base.rglob("*.sh")):
        lines = f.read_text(errors="replace").splitlines()
        # map each line to its enclosing function's end line
        func_end = {}
        open_func = None
        depth = 0
        for i, line in enumerate(lines):
            if FUNC_DEF.match(line.strip()) and open_func is None:
                open_func = i
                depth = 1
                continue
            if open_func is not None:
                # naive brace counting (codebase has no stray braces in strings on these paths)
                opens = len(re.findall(r"(?<!\\)\{", line))
                closes = len(re.findall(r"(?<!\\)\}", line))
                depth += opens - closes
                if depth <= 0:
                    func_end[open_func] = i
                    open_func = None
        for i, line in enumerate(lines):
            if not PATTERN.match(line):
                continue
            # enclosing function: the last func_def line before i
            enc = None
            for fd in func_end:
                if fd < i <= func_end.get(fd, -1):
                    if enc is None or fd > enc:
                        enc = fd
            if enc is None:
                continue
            end = func_end[enc]
            # walk from hit+1 to function close: any real statement -> SAFE
            dangerous = True
            blocker = ""
            for j in range(i + 1, end):
                s = lines[j].strip()
                if not s or s.startswith("#"):
                    continue
                first = s.split()[0].rstrip(";")
                if first in CLOSERS or first.startswith("elif") or s.startswith(";;"):
                    continue
                dangerous = False
                blocker = s
                break
            hits.append((f.relative_to(ROOT), i + 1, line.strip(),
                         "DANGEROUS" if dangerous else "safe", blocker[:60]))

dangerous = [h for h in hits if h[3] == "DANGEROUS"]
print(f"scanned modules/runtime/bin: {len(hits)} sites, {len(dangerous)} DANGEROUS\n")
for rel, ln, code, verdict, blocker in hits:
    tag = "*** " if verdict == "DANGEROUS" else "    "
    print(f"{tag}{rel}:{ln}  [{verdict}]")
    print(f"       {code}")
    if blocker:
        print(f"       after: {blocker}")
