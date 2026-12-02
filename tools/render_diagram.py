"""Renders docs/img/architecture.png from an inline SVG using Playwright (Chromium).

Usage:  python tools/render_diagram.py
The mermaid version of the same diagram lives in README.md and docs/architecture.md.
"""
from pathlib import Path

from playwright.sync_api import sync_playwright

CHROME = "/usr/bin/google-chrome"  # any Chrome/Chromium binary works; adjust the path for your machine
W, H = 1700, 980
NAVY, GOLD, INK, MUTED = "#14244A", "#C9A04A", "#1d2433", "#5b6478"

parts: list[str] = []


def box(x, y, w, h, title, lines=(), fill="#ffffff", stroke=NAVY, title_color=NAVY, dashed=False, rx=14):
    dash = ' stroke-dasharray="7 5"' if dashed else ""
    parts.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{rx}" fill="{fill}" stroke="{stroke}" stroke-width="2"{dash}/>')
    parts.append(f'<text x="{x + 16}" y="{y + 28}" font-size="19" font-weight="700" fill="{title_color}">{title}</text>')
    for i, line in enumerate(lines):
        parts.append(f'<text x="{x + 16}" y="{y + 54 + i * 21}" font-size="14.5" fill="{MUTED}">{line}</text>')


def group(x, y, w, h, label, stroke=GOLD):
    parts.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="20" fill="#fbf8f1" stroke="{stroke}" stroke-width="2.5" stroke-dasharray="10 6"/>')
    parts.append(f'<text x="{x + 20}" y="{y + 32}" font-size="18" font-weight="700" fill="{GOLD}" letter-spacing="1">{label}</text>')


def arrow(x1, y1, x2, y2, label="", dashed=False, color=NAVY, lx=None, ly=None, anchor="middle"):
    dash = ' stroke-dasharray="6 5"' if dashed else ""
    parts.append(f'<line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" stroke="{color}" stroke-width="2.4"{dash} marker-end="url(#a)"/>')
    if label:
        mx = lx if lx is not None else (x1 + x2) / 2
        my = ly if ly is not None else (y1 + y2) / 2 - 8
        parts.append(f'<text x="{mx}" y="{my}" font-size="13.5" fill="{INK}" text-anchor="{anchor}" paint-order="stroke" stroke="#ffffff" stroke-width="5">{label}</text>')


def poly(points, label="", dashed=False, color=NAVY, lx=None, ly=None, anchor="middle"):
    dash = ' stroke-dasharray="6 5"' if dashed else ""
    pts = " ".join(f"{x},{y}" for x, y in points)
    parts.append(f'<polyline points="{pts}" fill="none" stroke="{color}" stroke-width="2.4"{dash} marker-end="url(#a)"/>')
    if label:
        parts.append(f'<text x="{lx}" y="{ly}" font-size="13.5" fill="{INK}" text-anchor="{anchor}" paint-order="stroke" stroke="#ffffff" stroke-width="5">{label}</text>')


GREEN, PURPLE = "#2f7d4f", "#6b4bb8"

# ---- actors and GitHub (left column) --------------------------------------------------------
box(30, 150, 240, 100, "Broker", ["Browser or phone", "Signs in to the panel"], fill="#eef1f8")
box(30, 330, 240, 120, "GitHub + Actions", ["Static sites: deploy on push", "Functions: manual publish", "from the CLI"], fill="#f0f0f0", stroke="#444", title_color="#333")
box(30, 560, 240, 100, "Prospect", ["Finds the landing page", "Taps the WhatsApp button"], fill="#eef1f8")

# ---- Azure resource group -------------------------------------------------------------------
group(310, 100, 1020, 830, "AZURE  ·  ONE RESOURCE GROUP PER CLIENT")

box(350, 150, 280, 140, "Static Web App · Panel", ["HTML + CSS + JS, no framework", "Funnel, Clients, Messages, Policies,", "Consortiums, Financing, Finance,", "Commissions, Billing"])
box(350, 560, 280, 120, "Static Web App · Landing", ["One static page + assets", "Button opens a WhatsApp chat", "with the business number"])

box(760, 150, 320, 330, "Azure Functions · Python", ["HTTP API, Bearer-token auth", "", "5 daily timers:", "billing, rate adjustments,", "renewals, reviews, consortiums", "", "Webhook endpoint for the", "WhatsApp provider", "", "Signed webhook (secret required)", "System-assigned managed identity"])

box(1160, 150, 140, 100, "Azure SQL", ["Basic tier", "Numbered", "migrations"])
box(1160, 290, 140, 100, "Blob Storage", ["Private", "container", "Policy PDFs"])
box(1160, 430, 140, 100, "Key Vault", ["RBAC mode", "All secrets"], fill="#fff8e6", stroke=GOLD, title_color=GOLD)

box(350, 740, 450, 150, "Guard rails on the group", ["Tags: client / project / environment", "Monthly budget, alerts at 80% and 100%", "CanNotDelete lock", "Key Vault soft-delete (7 days)"], stroke=GOLD, title_color=GOLD)
box(830, 740, 470, 150, "Access control", ["MFA on the admin accounts", "Function reads secrets with its managed identity", "App secrets are Key Vault references; none in Git", "SQL firewall kept minimal"], stroke=GOLD, title_color=GOLD)

# ---- externals (right) ----------------------------------------------------------------------
box(1370, 570, 300, 130, "WhatsApp provider API", ["Business app + API on one", "number (Coexistence).", "Templates, free text, webhooks"], fill="#eef7f0", stroke=GREEN, title_color=GREEN)
box(1370, 760, 300, 100, "Customer's WhatsApp", ["Receives reminders and", "welcome messages; replies"], fill="#eef7f0", stroke=GREEN, title_color=GREEN)
box(1370, 150, 300, 130, "Zoho Mail", ["Corporate email on the client's", "own domain. DNS: MX, SPF, DKIM.", "Independent of the app."], fill="#f3eefc", stroke=PURPLE, title_color=PURPLE)

# ---- arrows ---------------------------------------------------------------------------------
arrow(270, 200, 350, 200, "HTTPS", lx=310, ly=186)
arrow(270, 620, 350, 620, "HTTPS", lx=310, ly=606)
arrow(270, 360, 350, 255, "deploy", lx=300, ly=330)
arrow(270, 420, 350, 585, "deploy", lx=300, ly=520)
arrow(630, 220, 760, 220, "REST", lx=695, ly=206)
arrow(1080, 200, 1160, 200, "SQL", lx=1120, ly=186)
arrow(1080, 340, 1160, 340, "PDFs", lx=1120, ly=326)
arrow(1080, 480, 1160, 480, "secrets", dashed=True, lx=1120, ly=466)
poly([(880, 480), (880, 610), (1370, 610)], "send template / free text (HTTPS, API key)", lx=1090, ly=598)
poly([(1370, 665), (1000, 665), (1000, 480)], "delivery status + inbound / app-echo webhooks", dashed=True, color=GREEN, lx=1185, ly=690)
arrow(1520, 700, 1520, 760, "", color=GREEN)

parts.append(f'<text x="{W/2}" y="{H-22}" font-size="15" fill="{MUTED}" text-anchor="middle">Broker management system + landing page · Azure architecture (names and identifiers intentionally omitted)</text>')

svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}" font-family="Outfit, Inter, Segoe UI, Arial, sans-serif">
<defs><marker id="a" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="8" markerHeight="8" orient="auto-start-reverse"><path d="M0 0 L10 5 L0 10 z" fill="{NAVY}"/></marker></defs>
<rect width="{W}" height="{H}" fill="#ffffff"/>
<text x="30" y="46" font-size="30" font-weight="700" fill="{NAVY}">Insurance brokerage platform on Azure</text>
<text x="30" y="72" font-size="16" fill="{MUTED}">Serverless backend · static front ends · secrets in Key Vault · WhatsApp through a provider API</text>
{''.join(parts)}
</svg>'''

root = Path(__file__).resolve().parents[1]
out = root / "docs" / "img"
out.mkdir(parents=True, exist_ok=True)
(out / "architecture.svg").write_text(svg, encoding="utf-8")

with sync_playwright() as pw:
    browser = pw.chromium.launch(executable_path=CHROME, args=["--no-sandbox"])
    page = browser.new_page(viewport={"width": W, "height": H}, device_scale_factor=1)
    page.set_content(f"<html><body style='margin:0'>{svg}</body></html>")
    page.screenshot(path=str(out / "architecture.png"), full_page=False)
    browser.close()
print("wrote", out / "architecture.png")
