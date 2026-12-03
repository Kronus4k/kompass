from kompass.load_docs import MAX_CHARS, chunk_markdown, chunks_for


def test_split_at_headings_with_path():
    text = "# Title\nintro\n## Restart\nstep one\n### Detail\nmore\n## Costs\nnumbers"
    heads = [h for h, _ in chunk_markdown(text)]
    assert heads == ["Title", "Title > Restart", "Title > Restart > Detail", "Title > Costs"]


def test_long_section_split_at_blank_lines():
    para = "x" * 1000
    parts = chunk_markdown("## Long\n" + "\n\n".join([para] * 4))
    assert len(parts) >= 2 and all(len(b) <= MAX_CHARS + 10 for _, b in parts)


def test_chunks_for_reads_contracts_and_docs(tmp_path):
    (tmp_path / "contracts").mkdir()
    (tmp_path / "docs").mkdir()
    (tmp_path / "README.md").write_text("# Slussen\nhello")
    (tmp_path / "contracts" / "orders.yaml").write_text("name: orders\n")
    (tmp_path / "docs" / "ops.md").write_text("## Runbook\nrestart")
    paths = sorted({r[2] for r in chunks_for(tmp_path, "slussen")})
    assert paths == ["README.md", "contracts/orders.yaml", "docs/ops.md"]
    ids = [r[0] for r in chunks_for(tmp_path, "slussen")]
    assert len(ids) == len(set(ids))
