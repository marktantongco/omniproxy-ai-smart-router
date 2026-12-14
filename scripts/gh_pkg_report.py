#!/usr/bin/env python3
"""Report file count / total size / largest files of the bundle, split by candidate
publish-exclusion rules (private keys, pycache, binaries, archives, git dirs)."""
import os, sys

ROOT = "/home/z/my-project/download/opencode-unlimited-models-final"

EXCLUDE_DIRS = {".git", "__pycache__", "node_modules", ".venv"}
EXCLUDE_SUFFIXES = (".pyc", ".pyo", ".tar.gz", ".tgz", ".zip", ".jar")

files = []
for dirpath, dirnames, filenames in os.walk(ROOT):
    dirnames[:] = [d for d in dirnames if d not in EXCLUDE_DIRS]
    for fn in filenames:
        p = os.path.join(dirpath, fn)
        rel = os.path.relpath(p, ROOT)
        try:
            sz = os.path.getsize(p)
        except OSError:
            continue
        files.append((rel, sz))

total = sum(s for _, s in files)
print(f"FILES: {len(files)}  TOTAL: {total/1024/1024:.2f} MiB")
print("\n-- TOP 25 LARGEST --")
for rel, sz in sorted(files, key=lambda x: -x[1])[:25]:
    print(f"{sz/1024:10.1f} KiB  {rel}")

print("\n-- EXECUTABLE/BINARY CANDIDATES (no known text ext, >200KiB) --")
text_ext = (".md", ".sh", ".py", ".ts", ".js", ".mjs", ".go", ".json", ".yml",
            ".yaml", ".toml", ".lock", ".jsonc", ".ps1", ".cmd", ".txt", ".svg",
            ".jsonl", ".gitignore", ".npmrc", ".example", ".pub", ".conf", "")
for rel, sz in sorted(files, key=lambda x: -x[1]):
    ext = os.path.splitext(rel)[1].lower()
    if ext not in text_ext and sz > 200 * 1024:
        print(f"{sz/1024:10.1f} KiB  {rel}")

print("\n-- KEY MATERIAL PRESENT --")
for rel, sz in files:
    if rel.startswith("keys/") or rel.endswith(".pem") or ".env.local" in rel:
        print(f"{sz:10d} B     {rel}")

print("\n-- ENV / CREDENTIAL-NAMED FILES --")
for rel, sz in files:
    low = rel.lower()
    if any(k in low for k in (".env", "credential", "secret", "token")):
        print(f"{sz:10d} B     {rel}")
