"""Draws docs/images/platform_flow.png: Slussen (data platform) and Kompass (AI layer) as one flowchart.
Usage: python tools/draw_platform.py   (needs cairosvg)
"""
from pathlib import Path

OUT = Path(__file__).resolve().parents[1] / "docs" / "images"
import cairosvg

FONT = "Arial, Helvetica, sans-serif"
NAVY, INK, GREY, RULE, LIGHT, ACCENT, PALE = (
    "#0B2545", "#1F2933", "#52606D", "#9AA5B1", "#F0F2F5", "#1D6FA3", "#E8F1F8")
W, H = 1400, 760
BW, GAP, X0 = 190, 36, 40
COL = [X0 + i * (BW + GAP) for i in range(6)]
L1Y, L2Y, BH1, BH2 = 190, 420, 118, 138


def esc(t):
    return t.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def text(x, y, s, size, color=INK, weight="normal", anchor="start", spacing=0):
    return (f'<text x="{x}" y="{y}" font-family="{FONT}" font-size="{size}" fill="{color}" font-weight="{weight}" '
            f'text-anchor="{anchor}" letter-spacing="{spacing}">{esc(s)}</text>')


def arrow(x1, y1, x2, y2, color=RULE, width=2):
    return (f'<line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" stroke="{color}" stroke-width="{width}" '
            f'marker-end="url(#a{"k" if color != RULE else "g"})"/>')


def box(col, y, h, title, lines, tech, kompass, end=False):
    x = COL[col]
    if kompass:
        fill, bar, tc, lc = ("#FFFFFF", ACCENT, NAVY, INK)
        if end:
            fill, tc, lc = NAVY, "#FFFFFF", "#C9D6E3"
        out = [f'<rect x="{x}" y="{y}" width="{BW}" height="{h}" fill="{fill}" stroke="{ACCENT}" stroke-width="1.2"/>',
               f'<rect x="{x}" y="{y}" width="{BW}" height="5" fill="{bar}"/>']
        out.append(text(x + 14, y + 32, title, 16, tc, "bold"))
        for j, l in enumerate(lines):
            out.append(text(x + 14, y + 56 + j * 19, l, 13.5, lc))
        out.append(text(x + 14, y + h - 14, tech, 13.5, "#FFFFFF" if end else ACCENT, "bold"))
    else:
        fill = "#5B6B7C" if end else LIGHT
        tc, lc = ("#FFFFFF", "#E4E7EB") if end else (INK, GREY)
        out = [f'<rect x="{x}" y="{y}" width="{BW}" height="{h}" fill="{fill}"/>']
        out.append(text(x + 14, y + 28, title, 14.5, tc, "bold"))
        for j, l in enumerate(lines):
            out.append(text(x + 14, y + 50 + j * 17, l, 12.5, lc))
        out.append(text(x + 14, y + h - 12, tech, 12, "#E4E7EB" if end else GREY, "bold"))
    return out


p = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">',
     '<defs>'
     f'<marker id="ag" markerWidth="11" markerHeight="11" refX="10" refY="5.5" orient="auto" markerUnits="userSpaceOnUse"><path d="M0,0 L11,5.5 L0,11 z" fill="{RULE}"/></marker>'
     f'<marker id="ak" markerWidth="11" markerHeight="11" refX="10" refY="5.5" orient="auto" markerUnits="userSpaceOnUse"><path d="M0,0 L11,5.5 L0,11 z" fill="{ACCENT}"/></marker>'
     '</defs>',
     f'<rect width="{W}" height="{H}" fill="white"/>',
     text(X0, 56, "Slussen moves the store's data to dashboards; Kompass turns it into trusted AI answers", 25, NAVY, "bold"),
     text(X0, 86, "A real business case: Olist, a Brazilian e-commerce marketplace. From raw store files to an answer someone can act on.", 15, GREY),
     f'<line x1="{X0}" y1="104" x2="{W - X0}" y2="104" stroke="{NAVY}" stroke-width="2"/>']

# column headers
for col, label in [(0, "SOURCE"), (1, "INGEST AND CHECK"), (2, "STORE"), (3, "MODEL"), (4, "SERVE"), (5, "END RESULT")]:
    p.append(text(COL[col], 136, label, 12, GREY, "bold", spacing=1))
    p.append(f'<line x1="{COL[col]}" y1="144" x2="{COL[col] + BW}" y2="144" stroke="#CBD2D9" stroke-width="1"/>')

# lane 1: Slussen (foundation, muted)
p.append(text(X0, L1Y - 14, "SLUSSEN  ·  DATA PLATFORM (FOUNDATION)", 12.5, GREY, "bold", spacing=0.5))
s = [(0, "Olist store data", ["orders, payments,", "reviews, daily files"], "AWS S3 landing"),
     (1, "Data contracts", ["every file checked;", "bad batches quarantined"], "Airflow, contracts"),
     (2, "Bronze, Silver", ["loaded as delivered,", "then cleaned"], "Snowpipe, Snowflake"),
     (3, "Gold", ["star schema: orders,", "GMV, retention"], "row access by market"),
     (4, "Semantic layer", ["agreed business", "metrics"], "Cortex Analyst"),
     (5, "Dashboards", ["sales, delivery and", "retention by market"], "Power BI")]
for col, t, l, tech in s:
    p += box(col, L1Y, BH1, t, l, tech, False, end=(col == 5))
    if col < 5:
        p.append(arrow(COL[col] + BW + 2, L1Y + BH1 / 2, COL[col + 1] - 3, L1Y + BH1 / 2))

# lane 2: Kompass (highlight)
panel_y = L2Y - 46
p.append(f'<rect x="{COL[2] - 18}" y="{panel_y}" width="{COL[5] + BW + 18 - (COL[2] - 18)}" height="{BH2 + 70}" fill="{PALE}"/>')
p.append(text(COL[5] + BW, L2Y - 16, "KOMPASS  ·  AI LAYER", 14, ACCENT, "bold", "end", 0.5))
k = [(2, "AI reads reviews", ["translate, remove", "personal details, tag", "the complaint type"], "Cortex AI functions"),
     (3, "Ready to search", ["reviews by meaning,", "with weights per", "market"], "Cortex Search"),
     (4, "AI assistants", ["one per region:", "numbers first, then", "customer quotes"], "Cortex Agents"),
     (5, "Answers people trust", ["in Claude or Snowflake,", "signed in, own region", "only"], "MCP server, OAuth")]
for col, t, l, tech in k:
    p += box(col, L2Y, BH2, t, l, tech, True, end=(col == 5))
    if col < 5:
        p.append(arrow(COL[col] + BW + 2, L2Y + BH2 / 2, COL[col + 1] - 3, L2Y + BH2 / 2, ACCENT, 2.5))

# hand-offs from Slussen to Kompass (read only)
for col, label in [(2, "reviews"), (3, "orders, GMV"), (4, "same metrics")]:
    x = COL[col] + BW / 2
    p.append(arrow(x, L1Y + BH1 + 2, x, L2Y - 4, ACCENT, 2))
    p.append(f'<rect x="{x + 6}" y="{L1Y + BH1 + 22}" width="{len(label) * 7.4 + 10}" height="20" fill="white"/>')
    p.append(text(x + 11, L1Y + BH1 + 36, label, 12.5, ACCENT, "bold"))
p.append(text(COL[0], L1Y + BH1 + 70, "Kompass only reads from the platform:", 13, GREY))
p.append(text(COL[0], L1Y + BH1 + 89, "it never changes Slussen's data.", 13, GREY))

# trust band under Kompass
by = L2Y + BH2 + 52
p.append(f'<rect x="{COL[2] - 18}" y="{by}" width="{COL[5] + BW + 18 - (COL[2] - 18)}" height="62" fill="{NAVY}"/>')
p.append(text(COL[2], by + 26, "Checked on every change", 15, "#FFFFFF", "bold"))
p.append(text(COL[2], by + 48, "25 automated tests: numbers match the dashboards, right reviews found, no made-up quotes, attacks ignored",
              13.5, "#C9D6E3"))
p.append(text(COL[0], by + 26, "Same numbers on both paths:", 13, GREY, "bold"))
p.append(text(COL[0], by + 46, "Norte GMV R$409,522.85 in Power BI,", 13, GREY))
p.append(text(COL[0], by + 64, "Cortex Analyst and the Kompass agent", 13, GREY))

p.append(text(X0, H - 20, "Source: Slussen and Kompass repositories (github.com/Kronus4k). Grey: data platform; blue: Kompass AI layer.", 12, GREY))
p.append("</svg>")
svg = "\n".join(p)
(OUT / "platform_flow.svg").write_text(svg)
cairosvg.svg2png(bytestring=svg.encode(), write_to=str(OUT / "platform_flow.png"), output_width=W * 2)
print("ok")
