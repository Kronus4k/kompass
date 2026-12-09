"""Upload app/monitor to @KOMPASS_DB.OPS.APP_STAGE and (re)create the Streamlit app.

Usage: python -m kompass.deploy_app
"""

from __future__ import annotations

import sys
from pathlib import Path

APP_DIR = Path(__file__).resolve().parents[2] / "app" / "monitor"
PEOPLE = ["DATA_ENGINEER", "PRODUCT_OWNER", "EXEC"]


def main() -> int:
    from kompass.snow import connect, query

    with connect() as conn:
        for f in sorted(APP_DIR.glob("*.py")):
            query(conn, f"PUT file://{f} @KOMPASS_DB.OPS.APP_STAGE/monitor AUTO_COMPRESS = FALSE OVERWRITE = TRUE")
            print("uploaded", f.name)
        query(conn, "CREATE OR REPLACE STREAMLIT KOMPASS_DB.OPS.KOMPASS_MONITOR "
                    "FROM '@KOMPASS_DB.OPS.APP_STAGE/monitor' MAIN_FILE = 'streamlit_app.py' "
                    "QUERY_WAREHOUSE = BI_WH TITLE = 'Kompass monitoring' "
                    # Pinned: new apps default to the container runtime (PyPI, compute pool),
                    # which a trial account without external access cannot install.
                    "RUNTIME_NAME = 'SYSTEM$WAREHOUSE_RUNTIME' "
                    "COMMENT = 'Eval results over time and AI cost (KOMPASS_DB.OPS views)'")
        for role in PEOPLE:
            query(conn, f"GRANT USAGE ON SCHEMA KOMPASS_DB.OPS TO ROLE {role}")
            query(conn, f"GRANT USAGE ON STREAMLIT KOMPASS_DB.OPS.KOMPASS_MONITOR TO ROLE {role}")
        print(query(conn, "SHOW STREAMLITS IN SCHEMA KOMPASS_DB.OPS"))
    return 0


if __name__ == "__main__":
    sys.exit(main())
