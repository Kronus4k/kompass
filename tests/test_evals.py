from kompass.evals import matches_number, numbers_in, parse_agent_stream, search_texts, scorecard, Result


def test_numbers_with_thousands_and_percent():
    assert numbers_in("GMV was 409,522.85 and the rate 12.5%") == [409522.85, 12.5]


def test_matches_rate_as_percent():
    assert matches_number("The complaint rate is 23.41%.", 0.2341, 0.06, as_percent=True)
    assert not matches_number("The complaint rate is 25.00%.", 0.2341, 0.06, as_percent=True)


def test_parse_stream_final_response_and_tool_results():
    raw = "\n".join([
        "event: response.text.delta", 'data: {"text": "partial"}',
        "event: response",
        'data: {"content": [{"type": "tool_result", "tool_result": {"content": [{"json": {"searchResults": [{"review_text": "It came broken"}]}}]}}, {"type": "text", "text": "Final answer"}]}',
    ])
    out = parse_agent_stream(raw)
    assert out["text"] == "Final answer"
    assert search_texts(out["tool_results"]) == ["It came broken"]


def test_parse_stream_falls_back_to_deltas_and_reads_errors():
    raw = "event: response.text.delta\ndata: {\"text\": \"a\"}\nevent: response.text.delta\ndata: {\"text\": \"b\"}"
    assert parse_agent_stream(raw)["text"] == "ab"
    err = parse_agent_stream('event: error\ndata: {"code": "399504", "message": "denied"}')
    assert err["error"] == "denied"


def test_scorecard_counts():
    card = scorecard([Result("a", "numeric", True), Result("b", "numeric", False)])
    assert "| numeric | 1 | 2 |" in card and "| **all** | **1** | **2** |" in card
