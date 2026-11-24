import csv
import hashlib
import json
import subprocess
from pathlib import Path

from build_capture import generate_capture_screens
from build_clipboard import generate_clipboard_screens
from build_desk import generate_desk_screens
from build_flow import generate_flow_screens
from build_island import generate_island_screens
from build_settings import generate_settings_screens
from common_ui import DESIGN_DIR, PROTO_SRC_DIR


def build_interactive_index(jobs_meta: list[dict]) -> None:
    nav_buttons = []
    for i, item in enumerate(jobs_meta):
        active_cls = "active" if i == 0 else ""
        nav_buttons.append(
            f'<button class="nav-btn {active_cls}" onclick="selectScreen({i}, this)">'
            f'<span class="pid">{item["proto_id"]}</span>'
            f'<span class="pname">{item["label"]}</span></button>'
        )
    js_items = json.dumps(jobs_meta, ensure_ascii=False)
    html = f'''<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8" />
<title>织枢 WeavePivot V2.0 — 模块化高保真原型工作台</title>
<style>
  * {{ box-sizing: border-box; margin: 0; padding: 0; }}
  body {{ font-family: -apple-system, "PingFang SC", sans-serif; background: #0D1412; color: #EDF6F0; height: 100vh; display: flex; flex-direction: column; overflow: hidden; }}
  header {{ height: 56px; padding: 0 22px; background: rgba(22,33,30,0.92); border-bottom: 1px solid rgba(103,208,177,0.22); display: flex; align-items: center; justify-content: space-between; }}
  .brand {{ display: flex; align-items: center; gap: 12px; }}
  .brand h1 {{ font-size: 16px; font-weight: 600; }}
  .tag {{ padding: 2px 9px; border-radius: 999px; font-size: 11px; background: rgba(103,208,177,0.16); color: #8EEAD0; border: 1px solid rgba(103,208,177,0.35); }}
  .controls {{ display: flex; align-items: center; gap: 10px; }}
  .ctrl-btn {{ cursor: pointer; padding: 6px 14px; border-radius: 999px; border: 1px solid rgba(103,208,177,0.38); background: rgba(90,196,165,0.14); color: #D4EFE6; font-size: 12.5px; font-weight: 600; }}
  .ctrl-btn.on {{ background: #67D0B1; color: #0B221C; }}
  main {{ flex: 1; display: flex; overflow: hidden; }}
  aside {{ width: 300px; background: #121B19; border-right: 1px solid rgba(255,255,255,0.08); padding: 12px; overflow-y: auto; display: flex; flex-direction: column; gap: 6px; }}
  .nav-btn {{ cursor: pointer; text-align: left; padding: 10px 12px; border-radius: 12px; border: 1px solid transparent; background: transparent; color: #B7CCC8; display: flex; flex-direction: column; gap: 3px; }}
  .nav-btn:hover {{ background: rgba(255,255,255,0.05); }}
  .nav-btn.active {{ background: rgba(103,208,177,0.16); border-color: rgba(103,208,177,0.42); color: #FFFFFF; }}
  .pid {{ font-family: "SF Mono", monospace; font-size: 10.5px; color: #67D0B1; font-weight: 600; }}
  .pname {{ font-size: 12.5px; font-weight: 500; line-height: 17px; }}
  .stage {{ flex: 1; display: flex; align-items: center; justify-content: center; padding: 16px; overflow: auto; background: radial-gradient(circle at center, #182623 0%, #0B100F 100%); }}
  iframe {{ border: none; border-radius: 14px; box-shadow: 0 24px 64px rgba(0,0,0,0.55); transform-origin: center center; background: #111716; }}
</style>
</head>
<body>
  <header>
    <div class="brand">
      <img src="../assets/branding/app-icon/AppIcon.appiconset/app-icon-128@2x.png" style="width:28px;height:28px;border-radius:6px" />
      <h1>织枢 WeavePivot V2.0 · 模块化高保真原型与工程批注总控台</h1>
      <span class="tag">macOS 26+ Liquid Celadon Glass</span>
    </div>
    <div class="controls">
      <button id="specBtn" class="ctrl-btn" onclick="toggleSpec()">显示工程测量批注浮层：关闭</button>
      <a id="pngLink" class="ctrl-btn" href="#" target="_blank" style="text-decoration:none">打开 @2x 高清导出 PNG</a>
    </div>
  </header>
  <main>
    <aside>{"".join(nav_buttons)}</aside>
    <div class="stage" id="stageBox"><iframe id="protoFrame"></iframe></div>
  </main>
<script>
const ITEMS = {js_items};
let curIdx = 0, specOn = false;
function applySpec() {{
  try {{
    const doc = document.getElementById('protoFrame').contentDocument;
    if (doc && doc.body) doc.body.classList.toggle('show-spec', specOn);
  }} catch (e) {{}}
}}
function fitFrame(w, h) {{
  const box = document.getElementById('stageBox');
  const f = document.getElementById('protoFrame');
  f.style.width = w + 'px'; f.style.height = h + 'px';
  const s = Math.min((box.clientWidth - 32) / w, (box.clientHeight - 32) / h, 1);
  f.style.transform = 'scale(' + s.toFixed(3) + ')';
}}
function selectScreen(idx, btn) {{
  curIdx = idx;
  document.querySelectorAll('.nav-btn').forEach(b => b.classList.remove('active'));
  if (btn) btn.classList.add('active');
  const it = ITEMS[idx];
  const f = document.getElementById('protoFrame');
  f.onload = applySpec;
  f.src = it.rel_html;
  document.getElementById('pngLink').href = it.rel_png;
  fitFrame(it.width, it.height);
}}
function toggleSpec() {{
  specOn = !specOn;
  const b = document.getElementById('specBtn');
  b.classList.toggle('on', specOn);
  b.textContent = '显示工程测量批注浮层：' + (specOn ? '已开启' : '关闭');
  applySpec();
}}
window.addEventListener('resize', () => fitFrame(ITEMS[curIdx].width, ITEMS[curIdx].height));
selectScreen(0, document.querySelector('.nav-btn'));
</script>
</body>
</html>'''
    (DESIGN_DIR / "prototypes" / "index.html").write_text(html, encoding="utf-8")


def main() -> None:
    raw_jobs = []
    raw_jobs.extend(generate_island_screens())
    raw_jobs.extend(generate_desk_screens())
    raw_jobs.extend(generate_clipboard_screens())
    raw_jobs.extend(generate_capture_screens())
    raw_jobs.extend(generate_settings_screens())
    raw_jobs.extend(generate_flow_screens())

    jobs_payload = []
    proto_root = DESIGN_DIR / "prototypes"
    for html_path, w, h, png_str, proto_id in raw_jobs:
        png_path = Path(png_str)
        title_line = next((l for l in html_path.read_text(encoding="utf-8").splitlines() if "<title>" in l), "")
        label = title_line.replace("<title>", "").replace("</title>", "").split("·")[-1].strip()
        jobs_payload.append({
            "proto_id": proto_id,
            "label": label,
            "html": str(html_path),
            "png": str(png_path),
            "rel_html": str(html_path.relative_to(proto_root)),
            "rel_png": str(png_path.relative_to(proto_root)),
            "width": w,
            "height": h,
        })

    jobs_json = PROTO_SRC_DIR / "render-jobs.json"
    jobs_json.write_text(json.dumps(jobs_payload, indent=2, ensure_ascii=False), encoding="utf-8")
    # The page only uses the relative paths. Absolute ones would publish this machine's home directory.
    build_interactive_index([{k: v for k, v in job.items() if k not in ("html", "png")} for job in jobs_payload])

    subprocess.run(["swift", str(PROTO_SRC_DIR / "render_snapshots.swift"), str(jobs_json), str(DESIGN_DIR)], check=True)

    manifest_path = proto_root / "manifest-prototypes.csv"
    with manifest_path.open("w", newline="", encoding="utf-8") as fp:
        writer = csv.writer(fp)
        writer.writerow(["proto_id", "module", "png_path", "html_source", "logical_viewport_pt", "export_pixels_2x", "sha256"])
        for item in jobs_payload:
            png_p = Path(item["png"])
            sha = hashlib.sha256(png_p.read_bytes()).hexdigest()
            mod = png_p.parent.name
            writer.writerow([
                item["proto_id"], mod,
                str(png_p.relative_to(DESIGN_DIR)),
                str(Path(item["html"]).relative_to(DESIGN_DIR)),
                f"{item['width']}x{item['height']}",
                f"{item['width']*2}x{item['height']*2}",
                sha
            ])
    print(f"Generated {len(jobs_payload)} Retina @2x prototypes and {manifest_path}")


if __name__ == "__main__":
    main()
