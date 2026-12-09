"""Draws docs/images/architecture.svg (and .png for the README) from one layout table.
Usage: python tools/draw_architecture.py [font-family]   (needs cairosvg for the PNG)
"""
import sys
from pathlib import Path

OUT = Path(__file__).resolve().parents[1] / "docs" / "images"
FONT = sys.argv[1] if len(sys.argv) > 1 else "Arial, Helvetica, sans-serif"

NAVY, INK, GREY, RULE, LIGHT = "#0B2545", "#1F2933", "#52606D", "#CBD2D9", "#F5F7FA"
ACCENT = "#1D6FA3"
W, H = 1200, 660
COLS = [40, 330, 620, 910]  # column x; each column 250 wide, 40 gutter
CW = 250
ROW1, ROW2, RH = 150, 312, 124

STAGES = ["1  Source: Olist data (read only)", "2  Prepare", "3  Retrieve and measure", "4  Serve"]
BOXES = {  # key: (col, row, title, lines, slussen?)
    "bronze": (0, 1, "Olist reviews", ["99,224 rows, Portuguese", "contract-gated, loaded by", "Snowpipe"], True),
    "gold": (0, 2, "Olist sales (star schema)", ["orders, GMV, retention", "SV_COMMERCIAL semantic view", "RAP_MARKET row access"], True),
    "enrich": (1, 1, "AI enrichment", ["stratified sample, 5,682 reviews", "translate, redact PII, classify", "cost gate; daily incremental task"], False),
    "facts": (1, 2, "REVIEW_FACTS", ["redacted English text only", "sample weights per market", "RAP_MARKET attached"], False),
    "search": (2, 1, "Cortex Search x 6", ["5 review services, one per market", "+ docs search (platform runbooks)", "hybrid; isolated by grant"], False),
    "sv": (2, 2, "Semantic views", ["SV_REVIEWS: weighted metrics", "SV_COMMERCIAL (Olist sales)", "Cortex Analyst runs as caller"], False),
    "agents": (3, 1, "Cortex Agents x 7", ["one per market + all markets", "+ ops agent: files GitHub issues", "review text treated as data"], False),
    "mcp": (3, 2, "MCP server", ["agents only, no SQL tool", "Claude signs in with OAuth", "the role decides the tools"], False),
}


def box_xy(col, row):
    return COLS[col], ROW1 if row == 1 else ROW2


def esc(t):
    return t.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def box(col, row, title, lines, slussen):
    x, y = box_xy(col, row)
    bar = GREY if slussen else ACCENT
    fill = LIGHT if slussen else "#FFFFFF"
    out = [f'<rect x="{x}" y="{y}" width="{CW}" height="{RH}" fill="{fill}" stroke="{RULE}"/>',
           f'<rect x="{x}" y="{y}" width="4" height="{RH}" fill="{bar}"/>',
           f'<text x="{x + 18}" y="{y + 30}" font-size="14" font-weight="700" fill="{INK}">{esc(title)}</text>']
    for i, line in enumerate(lines):
        out.append(f'<text x="{x + 18}" y="{y + 56 + i * 20}" font-size="12" fill="{GREY}">{esc(line)}</text>')
    return "\n".join(out)


def arrow(points):
    d = "M" + " L".join(f"{px} {py}" for px, py in points)
    return f'<path d="{d}" fill="none" stroke="{GREY}" stroke-width="1.3" marker-end="url(#arr)"/>'


def mid(row):
    return (ROW1 if row == 1 else ROW2) + RH // 2


def main():
    p = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}" font-family="{FONT}">',
         "<title>Kompass architecture: Olist data, AI enrichment, per-market search, semantic views, agents and MCP, with evals and governance</title>",
         f'<defs><marker id="arr" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto"><path d="M0 0 L10 5 L0 10 z" fill="{GREY}"/></marker></defs>',
         f'<rect width="{W}" height="{H}" fill="#FFFFFF"/>',
         f'<text x="40" y="48" font-size="22" font-weight="700" fill="{NAVY}">Kompass turns 99,205 customer reviews into tested, market-isolated answers</text>',
         f'<text x="40" y="74" font-size="13" fill="{GREY}">A real business case: Olist, a Brazilian e-commerce marketplace. Source data is read only; everything Kompass builds lives in KOMPASS_DB.</text>']
    for i, s in enumerate(STAGES):
        x = COLS[i]
        p.append(f'<text x="{x}" y="122" font-size="12" font-weight="700" fill="{NAVY}" letter-spacing="0.4">{esc(s.upper())}</text>')
        p.append(f'<line x1="{x}" y1="132" x2="{x + CW}" y2="132" stroke="{NAVY}" stroke-width="1.5"/>')
    for b in BOXES.values():
        p.append(box(*b))
    g = 20  # half gutter
    p += [
        arrow([(COLS[0] + CW, mid(1)), (COLS[1] - 2, mid(1))]),                       # bronze -> enrich
        arrow([(COLS[0] + CW, mid(2)), (COLS[1] - 2, mid(2))]),                       # gold -> facts (order context)
        arrow([(COLS[1] + CW // 2, ROW1 + RH), (COLS[1] + CW // 2, ROW2 - 2)]),        # enrich -> facts
        arrow([(COLS[1] + CW, mid(2) - 20), (COLS[2] - g, mid(2) - 20), (COLS[2] - g, mid(1)), (COLS[2] - 2, mid(1))]),  # facts -> search
        arrow([(COLS[1] + CW, mid(2) + 10), (COLS[2] - 2, mid(2) + 10)]),             # facts -> sv
        arrow([(COLS[2] + CW, mid(1)), (COLS[3] - 2, mid(1))]),                       # search -> agents
        arrow([(COLS[2] + CW, mid(2)), (COLS[3] - g, mid(2)), (COLS[3] - g, mid(1) + 30), (COLS[3] - 2, mid(1) + 30)]),  # sv -> agents
        arrow([(COLS[3] + CW // 2, ROW1 + RH), (COLS[3] + CW // 2, ROW2 - 2)]),        # agents -> mcp
    ]
    # bottom band: evals and governance
    by, bh = 476, 112
    bands = [(40, 540, "Evals: 25 of 25 pass", ["numeric 6/6 (Norte GMV ties out to the sales reports: 409,522.85)",
                                                  "retrieval 8/8, grounded 4/4 (LLM judge), security 7/7",
                                                  "PR gate in GitHub Actions; trends in a Streamlit app"]),
             (620, 540, "Governance and cost", ["Terraform + GitHub OIDC to AWS; key-pair CI user",
                                                "isolation by grant per market; RAP_MARKET on facts",
                                                "AI quota and a cost gate before every paid run"])]
    for x, w, title, lines in bands:
        p.append(f'<rect x="{x}" y="{by}" width="{w}" height="{bh}" fill="{LIGHT}" stroke="{RULE}"/>')
        p.append(f'<rect x="{x}" y="{by}" width="4" height="{bh}" fill="{NAVY}"/>')
        p.append(f'<text x="{x + 18}" y="{by + 30}" font-size="14" font-weight="700" fill="{INK}">{esc(title)}</text>')
        for i, line in enumerate(lines):
            p.append(f'<text x="{x + 18}" y="{by + 56 + i * 20}" font-size="12" fill="{GREY}">{esc(line)}</text>')
    p.append(f'<text x="40" y="{H - 28}" font-size="11" fill="{GREY}">Source: Kompass repository; eval run cf790cac3ac3, 6 December 2026.</text>')
    # legend
    lx = 800
    for dx, fill, bar, label in [(0, LIGHT, GREY, "Olist data platform"), (150, "#FFFFFF", ACCENT, "Kompass (KOMPASS_DB)")]:
        p.append(f'<rect x="{lx + dx}" y="{H - 40}" width="16" height="12" fill="{fill}" stroke="{RULE}"/>'
                 f'<rect x="{lx + dx}" y="{H - 40}" width="3" height="12" fill="{bar}"/>'
                 f'<text x="{lx + dx + 22}" y="{H - 30}" font-size="11" fill="{GREY}">{label}</text>')
    p.append("</svg>")
    svg = "\n".join(p)
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "architecture.svg").write_text(svg)
    try:
        import cairosvg
        cairosvg.svg2png(bytestring=svg.encode(), write_to=str(OUT / "architecture.png"), output_width=W * 2)
    except ImportError:
        pass


if __name__ == "__main__":
    main()
