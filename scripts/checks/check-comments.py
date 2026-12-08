#!/usr/bin/env python3
"""Fail on comment blocks longer than 3 lines (docs/conventions/repo.md, "Comments").

Scans tracked .yaml/.yml/.tf/.hcl/.sh/.ctmpl files. A block at the top of a file
(after a shebang) is allowed only for files listed in comment-headers.txt.
"""
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
MAX = 3
PATTERNS = ["*.yaml", "*.yml", "*.tf", "*.hcl", "*.sh", "*.ctmpl"]
HEADERS = Path(__file__).with_name("comment-headers.txt")


def blocks(lines, ctmpl):
    """Yield (first line number, length, is_header) of each comment block."""
    i, n = 0, len(lines)
    first = 1 if lines and lines[0].startswith("#!") else 0
    while i < n:
        s = lines[i].strip()
        if ctmpl and "{{" in s and "/*" in s:
            j = i
            while j < n and "*/" not in lines[j]:
                j += 1
            yield i + 1, j - i + 1, i == first
            i = j + 1
        elif s.startswith("#") and not s.startswith("#!"):
            j = i
            while j < n and lines[j].strip().startswith("#"):
                j += 1
            yield i + 1, j - i, i == first
            i = j
        else:
            i += 1


def check(files, allowed):
    errors = []
    for f in files:
        try:
            lines = (ROOT / f).read_text(encoding="utf-8").split("\n")
        except (OSError, UnicodeDecodeError):
            continue
        for start, length, header in blocks(lines, f.endswith(".ctmpl")):
            if length > MAX and not (header and f in allowed):
                errors.append(f"{f}:{start}: comment block of {length} lines (max {MAX}); move the narrative to docs/")
    return errors


def main() -> int:
    files = sys.argv[1:] or subprocess.run(
        ["git", "ls-files", *PATTERNS], cwd=ROOT, capture_output=True, text=True, check=True
    ).stdout.split()
    allowed = {l.strip() for l in HEADERS.read_text(encoding="utf-8").splitlines() if l.strip() and not l.startswith("#")}
    errors = check(files, allowed)
    for e in errors:
        print(e, file=sys.stderr)
    if not errors:
        print(f"comments: OK ({len(files)} files)")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
