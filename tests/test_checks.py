"""The two repo guards must catch what they claim to catch: a check that never fails proves nothing."""

import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def git(repo: Path, *args: str, env: dict | None = None) -> subprocess.CompletedProcess:
    return subprocess.run(["git", *args], cwd=repo, capture_output=True, text=True, env=env)


def make_repo(tmp: Path) -> Path:
    git(tmp, "init", "-q")
    git(tmp, "config", "user.name", "Owner")
    git(tmp, "config", "user.email", "owner@example.com")
    (tmp / "scripts" / "checks").mkdir(parents=True)
    for name in ("no_claude_attribution.sh", "no_identifiers.sh"):
        (tmp / "scripts" / "checks" / name).write_text((ROOT / "scripts" / "checks" / name).read_text())
    return tmp


def commit(repo: Path, message: str, author: str | None = None) -> None:
    (repo / "f.txt").write_text(message)
    git(repo, "add", "-A")
    args = ["commit", "-q", "-m", message]
    if author:
        args += ["--author", author]
    git(repo, *args)


def run(repo: Path, script: str, env: dict | None = None) -> int:
    return subprocess.run(["bash", f"scripts/checks/{script}"], cwd=repo, capture_output=True, env=env).returncode


def test_attribution_check_passes_clean_history(tmp_path):
    repo = make_repo(tmp_path)
    commit(repo, "feat: clean")
    assert run(repo, "no_claude_attribution.sh") == 0


def test_attribution_check_catches_co_author_trailer(tmp_path):
    repo = make_repo(tmp_path)
    commit(repo, "feat: x\n\nCo-Authored-By: Claude <noreply@anthropic.com>")
    assert run(repo, "no_claude_attribution.sh") == 1


def test_attribution_check_catches_claude_author(tmp_path):
    repo = make_repo(tmp_path)
    commit(repo, "feat: x", author="claude[bot] <bot@example.com>")
    assert run(repo, "no_claude_attribution.sh") == 1


def test_identifier_check_catches_account_url(tmp_path):
    repo = make_repo(tmp_path)
    (repo / "cfg.txt").write_text("host = myorg-myacct.snowflake" + "computing.com")
    git(repo, "add", "-A")
    assert run(repo, "no_identifiers.sh") == 1


def test_identifier_check_catches_private_key(tmp_path):
    repo = make_repo(tmp_path)
    (repo / "k.txt").write_text("-----BEGIN ENCRYPTED PRIVATE " + "KEY-----")
    git(repo, "add", "-A")
    assert run(repo, "no_identifiers.sh") == 1
