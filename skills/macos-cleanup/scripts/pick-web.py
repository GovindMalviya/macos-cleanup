#!/usr/bin/env python3
"""Checkbox GUI for cleanup candidates.

Reads the TSV that pick.sh produced, serves a local page on 127.0.0.1,
writes the chosen paths, then shuts down. Nothing leaves the machine.
"""
import http.server, socketserver, urllib.parse, webbrowser, os, sys, html, threading

TSV = "/tmp/macos-cleanup-candidates.tsv"
OUT = "/tmp/macos-cleanup-selected.txt"
HOME = os.path.expanduser("~")

rows = []
with open(TSV) as f:
    for line in f:
        parts = line.rstrip("\n").split("\t")
        # 6 fields: size path why class restore lastused (older rows: 3)
        if len(parts) < 3 or not parts[0].isdigit():
            continue
        cls = parts[3] if len(parts) > 3 else "cache"
        res = parts[4] if len(parts) > 4 and parts[4] != "-" else ""
        why = parts[2] + (f" · restore: {res}" if res else "")
        if cls in ("ask", "pkg"):
            why = "REVIEW: " + why   # opt-in rows stay unchecked
        rows.append((int(parts[0]), parts[1], why))
rows.sort(key=lambda r: -r[0])

if not rows:
    print("No candidates.", file=sys.stderr)
    sys.exit(0)

def human(mb):
    return f"{mb/1024:.1f} GB" if mb >= 1024 else f"{mb} MB"

# Anything flagged IN USE stays unchecked; the rest is pre-checked.
def safe(why):
    return not why.startswith("REVIEW: ")

total = sum(r[0] for r in rows)

items = []
for i, (mb, path, why) in enumerate(rows):
    checked = "checked" if safe(why) else ""
    warn = "" if safe(why) else " warn"
    items.append(f'''
    <label class="row{warn}">
      <input type="checkbox" name="p" value="{html.escape(path)}" data-mb="{mb}" {checked}>
      <span class="size">{human(mb)}</span>
      <span class="path">{html.escape(path.replace(HOME, "~"))}</span>
      <span class="why">{html.escape(why)}</span>
    </label>''')

PAGE = f"""<!DOCTYPE html><html><head><meta charset="utf-8">
<title>macOS Cleanup</title><style>
:root {{ --bg:#fff; --fg:#1a1a1a; --mut:#666; --line:#e3e3e3; --acc:#0066cc; --warnbg:#fff8e6; }}
@media (prefers-color-scheme:dark) {{
  :root {{ --bg:#1c1c1e; --fg:#f2f2f7; --mut:#98989d; --line:#38383a; --acc:#0a84ff; --warnbg:#3a3327; }}
}}
* {{ box-sizing:border-box; }}
body {{ font:14px -apple-system,BlinkMacSystemFont,sans-serif; background:var(--bg); color:var(--fg);
       margin:0; padding:24px 16px 120px; }}
.wrap {{ max-width:860px; margin:0 auto; }}
h1 {{ font-size:20px; margin:0 0 4px; }}
.sub {{ color:var(--mut); margin-bottom:20px; }}
.tools {{ margin-bottom:12px; }}
button {{ font:inherit; padding:6px 12px; border-radius:7px; border:1px solid var(--line);
          background:transparent; color:var(--acc); cursor:pointer; margin-right:6px; }}
.row {{ display:grid; grid-template-columns:22px 78px 1fr; gap:10px; align-items:baseline;
        padding:10px 12px; border-bottom:1px solid var(--line); cursor:pointer; }}
.row:hover {{ background:rgba(127,127,127,.07); }}
.row.warn {{ background:var(--warnbg); }}
input[type=checkbox] {{ width:17px; height:17px; accent-color:var(--acc); cursor:pointer; }}
.size {{ font-variant-numeric:tabular-nums; font-weight:600; }}
.path {{ font-family:ui-monospace,SFMono-Regular,Menlo,monospace; font-size:13px; word-break:break-all; }}
.why {{ grid-column:3; color:var(--mut); font-size:12px; }}
.bar {{ position:fixed; left:0; right:0; bottom:0; background:var(--bg);
        border-top:1px solid var(--line); padding:14px 16px; }}
.bar .wrap {{ display:flex; align-items:center; gap:14px; }}
#go {{ background:var(--acc); color:#fff; border:none; padding:10px 20px; font-weight:600; font-size:15px; }}
#go:disabled {{ opacity:.4; cursor:not-allowed; }}
#tot {{ font-weight:600; }}
@media (max-width:560px) {{ .row {{ grid-template-columns:22px 1fr; }} .why {{ grid-column:2; }} }}
</style></head><body><div class="wrap">
<h1>macOS Cleanup</h1>
<div class="sub">{len(rows)} items found, {human(total)} total. Highlighted rows are left unchecked — check them only if you are sure.</div>
<form method="POST" action="/go">
<div class="tools">
  <button type="button" onclick="setAll(true)">Select all</button>
  <button type="button" onclick="setAll(false)">Select none</button>
</div>
{"".join(items)}
<div class="bar"><div class="wrap">
  <span id="tot"></span>
  <span style="flex:1"></span>
  <button id="go" type="submit">Remove selected</button>
</div></div>
</form></div>
<script>
const boxes=[...document.querySelectorAll('input[name=p]')];
function fmt(mb){{return mb>=1024?(mb/1024).toFixed(1)+' GB':mb+' MB';}}
function upd(){{
  const s=boxes.filter(b=>b.checked);
  const mb=s.reduce((a,b)=>a+ +b.dataset.mb,0);
  document.getElementById('tot').textContent=s.length+' selected — '+fmt(mb)+' to free';
  document.getElementById('go').disabled=s.length===0;
}}
function setAll(v){{boxes.forEach(b=>b.checked=v);upd();}}
boxes.forEach(b=>b.addEventListener('change',upd));upd();
</script></body></html>"""

DONE = """<!DOCTYPE html><html><head><meta charset="utf-8"><title>Saved</title>
<style>body{font:15px -apple-system,sans-serif;text-align:center;padding:80px 20px;color:#1a1a1a;background:#fff}
@media(prefers-color-scheme:dark){body{background:#1c1c1e;color:#f2f2f7}}</style></head>
<body><h2>%d item(s) selected</h2><p>Close this tab and return to your terminal.</p></body></html>"""

class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass

    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.end_headers()
        self.wfile.write(PAGE.encode())

    def do_POST(self):
        n = int(self.headers.get("Content-Length", 0))
        body = self.rfile.read(n).decode()
        picked = urllib.parse.parse_qs(body).get("p", [])
        with open(OUT, "w") as f:
            f.write("\n".join(picked) + ("\n" if picked else ""))
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.end_headers()
        self.wfile.write((DONE % len(picked)).encode())
        print(f"{len(picked)} selected -> {OUT}", file=sys.stderr)
        threading.Thread(target=self.server.shutdown, daemon=True).start()

with socketserver.TCPServer(("127.0.0.1", 0), H) as srv:
    port = srv.server_address[1]
    url = f"http://127.0.0.1:{port}/"
    print(f"Opening {url} — pick your items, then click Remove selected.", file=sys.stderr)
    webbrowser.open(url)
    srv.serve_forever()
