"""Load a repository's docs into KOMPASS_DB.DOCS.DOC_CHUNKS (full reload for that repo).

Markdown is split at headings (levels 1 to 3), then at blank lines when a section is longer than
MAX_CHARS; each data contract (contracts/*.yaml) is one chunk, cut at MAX_YAML characters.
Usage: python -m kompass.load_docs <checkout dir> [repo name]
"""

from __future__ import annotations

import hashlib
import os
import re
import sys
from pathlib import Path

MAX_CHARS = 1800
MAX_YAML = 6000
PATTERNS = ["README.md", "contracts/*.yaml", "contracts/*.md", "docs/*.md"]


def split_lines(text: str, limit: int = MAX_CHARS) -> list[str]:
    """Cut text longer than limit at line breaks (tables, long contracts)."""
    out, part = [], ""
    for line in text.splitlines(keepends=True):
        if part and len(part) + len(line) > limit:
            out.append(part.strip())
            part = ""
        part += line
    if part.strip():
        out.append(part.strip())
    return out


def chunk_markdown(text: str) -> list[tuple[str, str]]:
    """[(heading path, text)] split at headings up to level 3, long sections split at blank lines."""
    sections, heads, buf = [], [], []

    def flush():
        body = "\n".join(buf).strip()
        if body:
            sections.append((" > ".join(heads), body))
        buf.clear()

    for line in text.splitlines():
        m = re.match(r"^(#{1,3})\s+(.*)", line)
        if m:
            flush()
            level = len(m.group(1))
            heads[:] = heads[: level - 1] + [m.group(2).strip()]
            buf.append(line)
        else:
            buf.append(line)
    flush()
    out = []
    for head, body in sections:
        if len(body) <= MAX_CHARS:
            out.append((head, body))
            continue
        part = ""
        for para in re.split(r"\n\s*\n", body):
            if part and len(part) + len(para) + 2 > MAX_CHARS:
                out.append((head, part.strip()))
                part = ""
            part += para + "\n\n"
        if part.strip():
            out.append((head, part.strip()))
    final = []
    for head, body in out:
        final += [(head, piece) for piece in (split_lines(body) if len(body) > MAX_CHARS else [body])]
    return final


def chunks_for(root: Path, repo: str) -> list[tuple]:
    rows = []
    for pattern in PATTERNS:
        for path in sorted(root.glob(pattern)):
            rel = path.relative_to(root).as_posix()
            text = path.read_text(encoding="utf-8", errors="replace")
            if path.suffix == ".yaml":
                parts = [(path.stem, piece) for piece in split_lines(text[:MAX_YAML * 4])]
            else:
                parts = chunk_markdown(text)
            for i, (head, body) in enumerate(parts):
                cid = hashlib.sha1(f"{repo}:{rel}:{i}".encode()).hexdigest()[:20]
                rows.append((cid, repo, rel, head[:500], body))
    return rows


def main(argv: list[str]) -> int:
    from kompass.snow import connect

    if not argv:
        print(__doc__)
        return 1
    root, repo = Path(argv[0]), (argv[1] if len(argv) > 1 else "slussen")
    rows = chunks_for(root, repo)
    sha = os.environ.get("DOCS_GIT_SHA", "")[:12]
    with connect() as conn:
        cur = conn.cursor()
        cur.execute("BEGIN")
        cur.execute("DELETE FROM KOMPASS_DB.DOCS.DOC_CHUNKS WHERE source_repo = %s", (repo,))
        cur.executemany(
            "INSERT INTO KOMPASS_DB.DOCS.DOC_CHUNKS (chunk_id, source_repo, source_path, heading, chunk_text, git_sha) "
            "VALUES (%s, %s, %s, %s, %s, %s)",
            [r + (sha,) for r in rows])
        cur.execute("COMMIT")
        cur.execute("SELECT source_path, COUNT(*) FROM KOMPASS_DB.DOCS.DOC_CHUNKS WHERE source_repo = %s "
                    "GROUP BY 1 ORDER BY 1", (repo,))
        for path, n in cur.fetchall():
            print(f"   {path}: {n} chunks")
    print(f"Loaded {len(rows)} chunks from {repo} ({sha})")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
