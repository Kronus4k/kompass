from pathlib import Path

from kompass.deploy import checksum, plan


def write(tmp: Path, name: str, text: str) -> Path:
    p = tmp / name
    p.write_text(text, encoding="utf-8")
    return p


def test_new_files_apply_in_name_order(tmp_path):
    b = write(tmp_path, "002_b.sql", "select 2;")
    a = write(tmp_path, "001_a.sql", "select 1;")
    todo, errors = plan([b, a], {})
    assert [f.name for f in todo] == ["001_a.sql", "002_b.sql"]
    assert errors == []


def test_applied_unchanged_file_is_skipped(tmp_path):
    a = write(tmp_path, "001_a.sql", "select 1;")
    todo, errors = plan([a], {"001_a.sql": checksum("select 1;")})
    assert todo == [] and errors == []


def test_applied_file_that_changed_fails(tmp_path):
    a = write(tmp_path, "001_a.sql", "select 1; -- edited")
    todo, errors = plan([a], {"001_a.sql": checksum("select 1;")})
    assert todo == []
    assert "changed after it was applied" in errors[0]


def test_line_endings_do_not_change_the_checksum():
    assert checksum("a\r\nb\r\n") == checksum("a\nb\n")
