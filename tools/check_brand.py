#!/usr/bin/env python3
"""python3 tools/check_brand.py -> exit 1 if the brand word appears outside the allowlist (PLAN D2).

The word is BRAND_NAME in Config/Brand.xcconfig. Tracked files are scanned (contents and paths), case-insensitively.
"""
import pathlib, re, subprocess, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
ALLOW = (
    "Config/Brand.xcconfig", "docs/", "README.md", "AGENTS.md", "CLAUDE.md", "LICENSE", "THIRD-PARTY-NOTICES.md",
    "Design/", "tools/mock/", ".github/", ".gitea/",
    # A table of the user's own topic names, one of which is literally the brand word.
    "Packages/InboxCore/Sources/InboxCore/ChannelDefaults.swift",
)

def brand() -> str:
    m = re.search(r"^BRAND_NAME\s*=\s*(\S+)", (ROOT / "Config/Brand.xcconfig").read_text(), re.M)
    if not m:
        sys.exit("BRAND_NAME not found in Config/Brand.xcconfig")
    return m.group(1)

def main() -> int:
    word = re.compile(re.escape(brand()), re.I)
    files = subprocess.run(["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"], cwd=ROOT,
                           capture_output=True, check=True).stdout.decode().split("\0")
    bad = []
    for rel in filter(None, files):
        if rel.startswith(ALLOW) or not (ROOT / rel).is_file():
            continue
        if word.search(rel):
            bad.append(f"{rel}: in the path")
        try:
            text = (ROOT / rel).read_text()
        except (UnicodeDecodeError, OSError):
            continue
        for n, line in enumerate(text.splitlines(), 1):
            if word.search(line):
                bad.append(f"{rel}:{n}: {line.strip()[:100]}")
    for b in bad:
        print(b)
    if bad:
        print(f"\nThe brand name must live only in Config/Brand.xcconfig ({len(bad)} place(s) outside the allowlist).")
        return 1
    print("check_brand: ok")
    return 0

if __name__ == "__main__":
    sys.exit(main())
