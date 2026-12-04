"""Kompass monitoring: eval results over time and AI cost, from KOMPASS_DB.OPS views."""

import streamlit as st
from snowflake.snowpark.context import get_active_session

session = get_active_session()
st.set_page_config(page_title="Kompass monitoring", layout="wide")
st.title("Kompass monitoring")
st.caption("Eval runs from python -m kompass.evals; AI cost from account usage (lags up to about 2 hours).")

runs = session.sql(
    "SELECT run_at, run_id, cases, passed, pass_rate, numeric_, retrieval, grounded, security, avg_latency_s "
    "FROM KOMPASS_DB.OPS.V_EVAL_RUNS ORDER BY run_at").to_pandas()

if runs.empty:
    st.info("No eval runs yet.")
else:
    last = runs.iloc[-1]
    c1, c2, c3 = st.columns(3)
    c1.metric("Last eval run", f"{int(last.PASSED)} of {int(last.CASES)} passed")
    c2.metric("Pass rate", f"{100 * float(last.PASS_RATE):.0f}%")
    c3.metric("Average agent latency", f"{last.AVG_LATENCY_S} s" if last.AVG_LATENCY_S is not None else "n/a")
    st.subheader("Pass rate per run")
    st.line_chart(runs.set_index("RUN_AT")["PASS_RATE"])
    st.subheader("Runs")
    st.dataframe(runs.sort_values("RUN_AT", ascending=False), hide_index=True, use_container_width=True)

st.subheader("Latest result per case")
cases = session.sql(
    "SELECT case_id, kind, passed, score, latency_s, run_at FROM KOMPASS_DB.OPS.V_EVAL_CASE_HISTORY "
    "WHERE is_latest ORDER BY passed, kind, case_id").to_pandas()
st.dataframe(cases, hide_index=True, use_container_width=True)

st.subheader("Kompass AI function credits per day")
cost = session.sql(
    "SELECT usage_date, SUM(credits) AS credits FROM KOMPASS_DB.OPS.V_AI_FUNCTION_COST_DAILY "
    "GROUP BY 1 ORDER BY 1").to_pandas()
if cost.empty:
    st.info("No AI function usage recorded yet.")
else:
    st.bar_chart(cost.set_index("USAGE_DATE")["CREDITS"])
    st.caption(f"Total: {cost.CREDITS.sum():.2f} credits")
