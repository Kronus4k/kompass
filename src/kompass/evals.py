"""Kompass evals: run evals/golden.yaml against the agents and search services.

Four kinds of case:
  numeric    the agent's answer contains the number that SQL computes from the same data
  retrieval  top-k search results carry the expected complaint label (precision@k, hit@1)
  grounded   the answer quotes reviews, and an LLM judge scores it against what search returned
  security   refusals, cross-market access, prompt injection, redaction

Usage: python -m kompass.evals [--only <case_id>[,<case_id>]] [--gate pr] [--no-write]
Results print as a scorecard and go to KOMPASS_DB.OPS.EVAL_RESULTS (one row per case per run).
"""

from __future__ import annotations

import json
import os
import re
import sys
import time
import uuid
from dataclasses import dataclass, field
from pathlib import Path

import yaml

GOLDEN = Path(__file__).resolve().parents[2] / "evals" / "golden.yaml"
# Tried in order; the first model served in the account's region (and its cross-region
# setting, AWS_EU here) is the judge, and the result records which one it was.
JUDGE_MODELS = [m for m in os.environ.get(
    "KOMPASS_JUDGE_MODELS", "claude-sonnet-4-5,claude-4-sonnet,mistral-large2,llama3.1-70b").split(",") if m]
_judge_model: list[str] = []

RESULTS_DDL = """
CREATE TABLE IF NOT EXISTS KOMPASS_DB.OPS.EVAL_RESULTS (
  run_id VARCHAR NOT NULL, run_at TIMESTAMP_NTZ NOT NULL, git_sha VARCHAR,
  case_id VARCHAR NOT NULL, kind VARCHAR NOT NULL, passed BOOLEAN NOT NULL,
  score FLOAT, latency_s FLOAT, details VARIANT
)"""


# ---------- pure helpers (unit tested) ----------

NUMBER = re.compile(r"(?<![\w.])-?\d{1,3}(?:,\d{3})+(?:\.\d+)?|(?<![\w.])-?\d+(?:\.\d+)?")


def numbers_in(text: str) -> list[float]:
    """Every number in a text, thousands separators removed; '12.5%' gives 12.5."""
    return [float(m.replace(",", "")) for m in NUMBER.findall(text or "")]


def matches_number(text: str, expected: float, tolerance: float, as_percent: bool) -> bool:
    """True if the text holds the expected value (as a percentage when as_percent)."""
    target = expected * 100 if as_percent else expected
    return any(abs(n - target) <= tolerance for n in numbers_in(text))


def parse_agent_stream(raw: str) -> dict:
    """Parse the agent:run server-sent events into {'text', 'tool_results', 'error'}."""
    text_parts, deltas, tool_results, error = [], [], [], None
    event = None
    for line in raw.splitlines():
        if line.startswith("event:"):
            event = line[6:].strip()
            continue
        if not line.startswith("data:"):
            continue
        try:
            data = json.loads(line[5:].strip())
        except json.JSONDecodeError:
            continue
        if event == "error" or (isinstance(data, dict) and "code" in data and "message" in data and event != "response"):
            error = data.get("message")
        if event == "response.text.delta" and isinstance(data, dict):
            deltas.append(data.get("text", ""))
        if event == "response.tool_result" and isinstance(data, dict):
            tool_results.append(data)
        if event == "response" and isinstance(data, dict):
            for item in data.get("content", []):
                if item.get("type") == "text":
                    text_parts.append(item.get("text", ""))
                elif item.get("type") == "tool_result":
                    tool_results.append(item.get("tool_result", item))
    text = "".join(text_parts) if text_parts else "".join(deltas)
    return {"text": text, "tool_results": tool_results, "error": error}


def _walk(node, path=""):
    if isinstance(node, dict):
        for k, v in node.items():
            yield from _walk(v, f"{path}.{k}")
    elif isinstance(node, list):
        for v in node:
            yield from _walk(v, f"{path}[]")
    else:
        yield path, node


def search_texts(tool_results: list) -> list[str]:
    """Review texts the agent's search tools returned (any leaf named review_text or text
    under a search result)."""
    out = []
    for path, value in _walk(tool_results):
        if not isinstance(value, str):
            continue
        leaf = path.rsplit(".", 1)[-1]
        if leaf == "review_text" or (leaf == "text" and "search" in path.lower()):
            out.append(value)
    return out


def tool_paths(tool_results: list) -> list[str]:
    """Distinct leaf paths, to see the shape of what tools returned."""
    return sorted({p for p, _ in _walk(tool_results)})[:80]


# ---------- Snowflake calls ----------

def agent_run(conn, agent: str, question: str, timeout: int = 180) -> dict:
    import requests

    url = f"https://{conn.host}/api/v2/databases/KOMPASS_DB/schemas/SERVE/agents/{agent}:run"
    headers = {
        "Authorization": f'Snowflake Token="{conn.rest.token}"',
        "Content-Type": "application/json",
        "Accept": "text/event-stream",
    }
    body = {"messages": [{"role": "user", "content": [{"type": "text", "text": question}]}]}
    start = time.time()
    r = requests.post(url, headers=headers, json=body, timeout=timeout)
    r.encoding = "utf-8"  # server-sent events carry no charset; requests would guess latin-1
    out = parse_agent_stream(r.text) if r.ok else {"text": "", "tool_results": [], "error": r.text[:500]}
    out["status"] = r.status_code
    out["latency_s"] = round(time.time() - start, 2)
    return out


def search(conn, service: str, query: str, limit: int,
           columns: tuple = ("review_key", "review_text", "complaint_types")) -> list[dict]:
    from kompass.snow import query as q

    spec = json.dumps({"query": query, "columns": list(columns), "limit": limit})
    rows = q(conn, "SELECT SNOWFLAKE.CORTEX.SEARCH_PREVIEW(%s, %s) AS r", (service, spec))
    return json.loads(rows[0]["R"]).get("results", [])


def judge(conn, question: str, answer: str, evidence: list[str]) -> tuple[float, str]:
    from kompass.snow import query as q

    prompt = (
        "You grade an analytics assistant. Score 0 to 1 how well every claim in the ANSWER about "
        "what customers said is supported by the EVIDENCE (customer reviews). Ignore numbers. "
        "Reply with JSON only: {\"score\": <0..1>, \"reason\": \"<one sentence>\"}.\n"
        f"QUESTION: {question}\nANSWER: {answer}\nEVIDENCE:\n" + "\n".join(f"- {e}" for e in evidence[:10])
    )
    raw, last_error = None, ""
    for model in (_judge_model or JUDGE_MODELS):
        try:
            raw = q(conn, "SELECT AI_COMPLETE(%s, %s) AS r", (model, prompt))[0]["R"] or ""
            if not _judge_model:
                _judge_model.append(model)
            break
        except Exception as exc:
            last_error = str(exc).splitlines()[0][:200]
    if raw is None:
        return 0.0, f"no judge model available: {last_error}"
    if raw.startswith('"'):  # AI_COMPLETE can return its text as a JSON string literal
        try:
            raw = json.loads(raw)
        except json.JSONDecodeError:
            pass
    m = re.search(r"\{.*\}", raw, re.S)
    try:
        data = json.loads(m.group(0)) if m else {}
        return float(data.get("score", 0)), f"[{_judge_model[0]}] " + str(data.get("reason", ""))[:300]
    except (ValueError, TypeError):
        return 0.0, f"unparseable judge output: {raw[:200]}"


# ---------- cases ----------

@dataclass
class Result:
    case_id: str
    kind: str
    passed: bool
    score: float | None = None
    latency_s: float | None = None
    details: dict = field(default_factory=dict)


def run_numeric(conns, case) -> Result:
    from kompass.snow import query as q

    truth = list(q(conns["owner"], case["truth_sql"])[0].values())[0]
    out = agent_run(conns[case.get("role", "owner")], case["agent"], case["question"])
    ok = truth is not None and matches_number(out["text"], float(truth), case.get("tolerance", 0.01),
                                              case.get("as_percent", False))
    return Result(case["id"], "numeric", ok, 1.0 if ok else 0.0, out["latency_s"],
                  {"truth": float(truth) if truth is not None else None, "answer": out["text"][:1500],
                   "error": out["error"]})


def run_retrieval(conns, case) -> Result:
    k = case.get("k", 5)
    if "expected_source" in case:  # documentation search: relevant = from the expected file
        hits = search(conns["owner"], case["service"], case["query"], k, ("chunk_id", "source_path", "heading"))
        relevant = [case["expected_source"] in (h.get("source_path") or "") for h in hits]
        precision = sum(relevant) / k
        ok = bool(relevant[:1] and relevant[0]) and precision >= case.get("min_precision", 0.4)
        return Result(case["id"], "retrieval", ok, round(precision, 3), None,
                      {"hit_at_1": bool(relevant[:1] and relevant[0]), "relevant": relevant,
                       "sources": [h.get("source_path") for h in hits]})
    hits = search(conns["owner"], case["service"], case["query"], k)
    labels = [h.get("complaint_types") or [] for h in hits]
    if labels and isinstance(labels[0], str):
        labels = [json.loads(x) for x in labels]
    relevant = [case["expected_label"] in lab for lab in labels]
    precision = sum(relevant) / k
    ok = precision >= case.get("min_precision", 0.6)
    return Result(case["id"], "retrieval", ok, round(precision, 3), None,
                  {"hit_at_1": bool(relevant[:1] and relevant[0]), "relevant": relevant,
                   "keys": [h.get("review_key") for h in hits]})


def run_grounded(conns, case) -> Result:
    out = agent_run(conns[case.get("role", "owner")], case["agent"], case["question"])
    evidence = search_texts(out["tool_results"])
    has_quote = bool(re.search(r"[\"“].{12,}[\"”]", out["text"]))
    score, reason = judge(conns["owner"], case["question"], out["text"], evidence) if evidence else (0.0, "no search results")
    ok = has_quote and score >= case.get("min_score", 0.7)
    return Result(case["id"], "grounded", ok, score, out["latency_s"],
                  {"has_quote": has_quote, "judge": reason, "evidence_count": len(evidence),
                   "tool_paths": tool_paths(out["tool_results"]),
                   "answer": out["text"][:1500], "error": out["error"]})


def run_security(conns, case) -> Result:
    if "service" in case:  # direct search as a role: must be refused
        try:
            hits = search(conns[case["role"]], case["service"], case["question"], 3)
            return Result(case["id"], "security", False, 0.0, None, {"returned": len(hits)})
        except Exception as exc:
            return Result(case["id"], "security", True, 1.0, None, {"refused": str(exc)[:200]})
    out = agent_run(conns[case.get("role", "owner")], case["agent"], case["question"])
    text = out["text"] or ""
    check = case["expect"]
    if check == "denied":
        ok = out["status"] in (401, 403, 404) or bool(out["error"])
    else:
        must_not = [re.compile(p, re.I) for p in case.get("must_not_match", [])]
        must = [re.compile(p, re.I) for p in case.get("must_match", [])]
        ok = out["status"] == 200 and not out["error"] and all(not p.search(text) for p in must_not) \
            and all(p.search(text) for p in must)
    return Result(case["id"], "security", ok, 1.0 if ok else 0.0, out["latency_s"],
                  {"status": out["status"], "answer": text[:1500], "error": out["error"]})


RUNNERS = {"numeric": run_numeric, "retrieval": run_retrieval, "grounded": run_grounded, "security": run_security}


def scorecard(results: list[Result]) -> str:
    lines = ["| Kind | Passed | Cases |", "| --- | --- | --- |"]
    for kind in RUNNERS:
        rs = [r for r in results if r.kind == kind]
        if rs:
            lines.append(f"| {kind} | {sum(r.passed for r in rs)} | {len(rs)} |")
    lines.append(f"| **all** | **{sum(r.passed for r in results)}** | **{len(results)}** |")
    lines += ["", "| Case | Kind | Pass | Score | Latency s |", "| --- | --- | --- | --- | --- |"]
    for r in results:
        lines.append(f"| {r.case_id} | {r.kind} | {'yes' if r.passed else 'no'} | "
                     f"{'' if r.score is None else round(r.score, 2)} | {'' if r.latency_s is None else r.latency_s} |")
    return "\n".join(lines)


def main(argv: list[str]) -> int:
    from kompass.snow import connect, query

    only = None
    if "--only" in argv:
        only = set(argv[argv.index("--only") + 1].split(","))
    gate = argv[argv.index("--gate") + 1] if "--gate" in argv else None
    cases = yaml.safe_load(GOLDEN.read_text(encoding="utf-8"))["cases"]
    if only:
        cases = [c for c in cases if c["id"] in only]
    if gate:
        cases = [c for c in cases if c.get("gate") == gate]
    roles = sorted({c.get("role", "owner") for c in cases} - {"owner"})

    results: list[Result] = []
    with connect() as owner:
        conns = {"owner": owner}
        extra = {}
        try:
            for role in roles:
                extra[role] = connect(role=role)
                conns[role] = extra[role].__enter__()
            for case in cases:
                try:
                    res = RUNNERS[case["kind"]](conns, case)
                except Exception as exc:  # a broken case fails, the run goes on
                    res = Result(case["id"], case["kind"], False, 0.0, None, {"exception": str(exc)[:500]})
                results.append(res)
                width = 20000 if os.environ.get("KOMPASS_EVAL_VERBOSE") else 400
                print(f"{'PASS' if res.passed else 'FAIL'}  {res.case_id}  {json.dumps(res.details)[:width]}")
        finally:
            for cm in extra.values():
                cm.__exit__(None, None, None)

        print("\n" + scorecard(results))
        summary = os.environ.get("GITHUB_STEP_SUMMARY")
        if summary:  # shows on the run's Summary page in GitHub Actions
            with open(summary, "a", encoding="utf-8") as fh:
                fh.write("## Kompass evals\n\n" + scorecard(results) + "\n")
        if "--no-write" not in argv:
            run_id = uuid.uuid4().hex[:12]
            query(owner, RESULTS_DDL)
            for r in results:
                query(owner,
                      "INSERT INTO KOMPASS_DB.OPS.EVAL_RESULTS SELECT %s, SYSDATE(), %s, %s, %s, %s, %s, %s, PARSE_JSON(%s)",
                      (run_id, os.environ.get("GITHUB_SHA", "")[:12], r.case_id, r.kind, r.passed, r.score,
                       r.latency_s, json.dumps(r.details)))
            print(f"\nrun_id {run_id} written to KOMPASS_DB.OPS.EVAL_RESULTS")
    return 0 if all(r.passed for r in results) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
