"""Draws docs/images/overview.svg and .png: the one-glance picture of Kompass for the README.
Plain words, no product names in the boxes; the detailed view is tools/draw_architecture.py.
Usage: python tools/draw_overview.py   (needs cairosvg for the PNG)
"""
from pathlib import Path

OUT = Path(__file__).resolve().parents[1] / "docs" / "images"
FONT = "Arial, Helvetica, sans-serif"
NAVY, INK, GREY, RULE, LIGHT, ACCENT, PALE = (
    "#0B2545", "#1F2933", "#52606D", "#CBD2D9", "#F5F7FA", "#1D6FA3", "#E8F1F8")
W, H = 1200, 515
X0, BW, GAP, Y, BH = 40, 200, 30, 150, 172

STEPS = [  # (number, title, lines, tech)
    ("1", "Real store data", ["99,000 reviews, orders", "and sales from Olist, a", "Brazilian online store"], "Snowflake tables"),
    ("2", "AI reads the reviews", ["translates them, removes", "personal details, tags", "the type of complaint"], "Cortex AI functions"),
    ("3", "Ready to search", ["reviews you can search", "by meaning, and agreed", "business metrics"], "Cortex Search + Analyst"),
    ("4", "AI assistants", ["one per region; answer", "with numbers first,", "then customer quotes"], "Cortex Agents"),
    ("5", "People ask questions", ["in Claude or Snowflake,", "signed in, and see only", "their own region"], "MCP server, OAuth"),
]


def esc(t):
    return t.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def text(x, y, s, size, color=INK, weight="normal", anchor="start"):
    return (f'<text x="{x}" y="{y}" font-family="{FONT}" font-size="{size}" fill="{color}" '
            f'font-weight="{weight}" text-anchor="{anchor}">{esc(s)}</text>')


def main():
    p = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">',
         f'<rect width="{W}" height="{H}" fill="white"/>',
         text(X0, 58, "Kompass turns customer reviews into trusted answers, in five steps", 26, NAVY, "bold"),
         text(X0, 88, "A real business case: customer reviews from Olist, a Brazilian e-commerce marketplace", 15, GREY),
         f'<line x1="{X0}" y1="108" x2="{W - X0}" y2="108" stroke="{NAVY}" stroke-width="2"/>']
    for i, (num, title, lines, tech) in enumerate(STEPS):
        x = X0 + i * (BW + GAP)
        last = i == len(STEPS) - 1
        fill = NAVY if last else LIGHT
        fg, sub = ("white", "#C9D6E3") if last else (INK, GREY)
        p.append(f'<rect x="{x}" y="{Y}" width="{BW}" height="{BH}" fill="{fill}"/>')
        p.append(f'<rect x="{x}" y="{Y}" width="{BW}" height="4" fill="{ACCENT}"/>')
        p.append(text(x + 18, Y + 42, num, 28, "white" if last else ACCENT, "bold"))
        p.append(text(x + 18, Y + 78, title, 17, fg, "bold"))
        for j, line in enumerate(lines):
            p.append(text(x + 18, Y + 106 + j * 20, line, 14, sub))
        p.append(f'<rect x="{x}" y="{Y + BH + 10}" width="{BW}" height="32" fill="{PALE}"/>')
        p.append(text(x + BW / 2, Y + BH + 31, tech, 15, NAVY, "bold", "middle"))
        if not last:  # chevron to the next step
            cx, cy = x + BW + GAP / 2, Y + BH / 2
            p.append(f'<path d="M{cx - 6},{cy - 10} L{cx + 5},{cy} L{cx - 6},{cy + 10}" '
                     f'fill="none" stroke="{NAVY}" stroke-width="2.5"/>')
    by = Y + BH + 66
    p.append(f'<rect x="{X0}" y="{by}" width="{W - 2 * X0}" height="58" fill="{PALE}"/>')
    p.append(f'<rect x="{X0}" y="{by}" width="4" height="58" fill="{ACCENT}"/>')
    p.append(text(X0 + 22, by + 25, "Checked on every change", 15, NAVY, "bold"))
    p.append(text(X0 + 22, by + 46, "25 automated tests (numbers match, right reviews found, "
                  "no made-up quotes, attacks ignored)  ·  access by role  ·  AI cost limit before every run",
                  14, INK))
    p.append(text(X0, H - 22, "Source: Kompass repository. Detailed architecture under How it works.", 12, GREY))
    p.append("</svg>")
    svg = "\n".join(p)
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "overview.svg").write_text(svg)
    try:
        import cairosvg
        cairosvg.svg2png(bytestring=svg.encode(), write_to=str(OUT / "overview.png"), output_width=W * 2)
    except ImportError:
        print("cairosvg not installed: SVG only")
    print("wrote", OUT / "overview.svg")


if __name__ == "__main__":
    main()
