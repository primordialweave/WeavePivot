import json
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[3]
DESIGN_DIR = REPO_ROOT / "design"
PROTO_SRC_DIR = DESIGN_DIR / "sources" / "prototypes"

SF_MAP = json.loads((PROTO_SRC_DIR / "sf-symbols.json").read_text(encoding="utf-8"))
CSS_TEXT = (PROTO_SRC_DIR / "weave_tokens.css").read_text(encoding="utf-8")

WP_ICONS = {}
for svg_path in (DESIGN_DIR / "assets" / "icons" / "feature").glob("icon-*.svg"):
    raw = svg_path.read_text(encoding="utf-8")
    raw = raw.replace('stroke="#000"', 'stroke="currentColor"').replace('fill="#000"', 'fill="currentColor"')
    WP_ICONS[svg_path.stem.replace("icon-", "")] = raw

MENU_SVG = (DESIGN_DIR / "assets" / "icons" / "menu-bar" / "icon-weavepivot-menu-bar-template.svg").read_text(encoding="utf-8").replace('fill="#000000"', 'fill="currentColor"')


def asset_url(rel_from_design: str) -> str:
    """Relative path from design/prototypes/<module>/screen.html -> ../../assets/..."""
    return f"../../{rel_from_design}"


def sf(name: str, size: int = 15, extra_style: str = "") -> str:
    uri = SF_MAP.get(name, SF_MAP["info"])
    return f'<span class="sf-icon" style="width:{size}px;height:{size}px;-webkit-mask-image:url(\'{uri}\');{extra_style}"></span>'


def wp(name: str, size: int = 18, extra_style: str = "") -> str:
    svg = WP_ICONS[name]
    return f'<span class="wp-svg" style="width:{size}px;height:{size}px;{extra_style}">{svg}</span>'


def menubar_html(notch: bool = True, awake: bool = False, paused: bool = False, crowded: bool = False, dark_bar: bool = False, custom_island_html: str = "", compact_crop: bool = False) -> str:
    fg = "#F4FAF7" if dark_bar else "#172623"
    bg = "rgba(14,22,20,0.48)" if dark_bar else "rgba(245,250,248,0.56)"
    center_html = ""
    if custom_island_html:
        center_html = custom_island_html
    elif notch:
        if awake:
            center_html = f'''
            <div class="notch-fused-island" style="position:absolute;left:50%;top:0;transform:translateX(-50%);width:246px;height:38px;border-radius:0 0 14px 14px;background:#000000;box-shadow:0 1.5px 0 #67D0B1, 0 6px 18px rgba(103,208,177,0.38);display:flex;align-items:center;justify-content:space-between;padding:0 14px;z-index:20;">
              <span style="display:inline-flex;width:16px;height:14px;color:#67D0B1">{MENU_SVG}</span>
              <span class="cam-lens"></span>
              <span style="width:7px;height:7px;border-radius:50%;background:#67D0B1;box-shadow:0 0 8px #67D0B1"></span>
            </div>'''
        else:
            center_html = '''
            <div class="notch-cutout" style="position:absolute;left:50%;top:0;transform:translateX(-50%);width:185px;height:32px;display:flex;align-items:center;justify-content:center;z-index:20;">
              <span class="cam-lens"></span>
            </div>'''
    extra_right = '<span>蓝牙</span><span>输入法</span><span>显示器</span>' if crowded else ''
    pause_pill = '<span class="badge badge-warn" style="padding:1px 6px;font-size:10px">已暂停</span>' if paused else ''
    left_menus = (
        f'{sf("apple", 13)}<span style="font-weight:700">织枢</span>'
        if compact_crop else
        f'{sf("apple", 14)}<span style="font-weight:700">织枢</span><span>文件</span><span>编辑</span><span>显示</span><span>窗口</span>'
    )
    right_menus = (
        f'<span style="display:inline-flex;align-items:center;justify-content:center;width:18px;height:16px;color:{fg}">{MENU_SVG}</span><span class="mono" style="font-size:11px;font-family:-apple-system,sans-serif">14:08</span>'
        if compact_crop else
        f'{extra_right}{pause_pill}<span style="display:inline-flex;align-items:center;justify-content:center;width:20px;height:18px;color:{fg}">{MENU_SVG}</span>{sf("wifi", 13)}{sf("search", 12)}{sf("battery", 15)}<span class="mono" style="font-size:11px;font-family:-apple-system,sans-serif">周三 14:08</span>'
    )
    return f'''
    <div style="position:relative;height:32px;padding:0 12px;display:flex;align-items:center;justify-content:space-between;white-space:nowrap;background:{bg};-webkit-backdrop-filter:blur(20px);font-size:12px;font-weight:500;color:{fg};border-bottom:0.5px solid rgba(128,150,145,0.16);z-index:30;">
      <div style="display:flex;align-items:center;gap:9px;white-space:nowrap;">{left_menus}</div>
      {center_html}
      <div style="display:flex;align-items:center;gap:9px;font-size:11.5px;white-space:nowrap;">{right_menus}</div>
    </div>'''


def sidebar_html(active: str = "desk", v02: bool = False) -> str:
    items = [
        ("desk", wp("weave-desk", 18), "织台", "24"),
        ("clipboard", sf("paste", 16), "剪贴板", "128"),
        ("capture", sf("region", 16), "截图记录", "16"),
    ]
    if v02:
        items.extend([
            ("flow", wp("weave-flow", 18), "织流", "3 预设"),
            ("toolbox", sf("archive", 16), "工具箱", "V0.2"),
        ])
    nav_rows = []
    for idx, (key, icon_html, label, count) in enumerate(items, start=1):
        is_act = key == active
        bg = "background:var(--jade-soft-bg);color:var(--jade-ink);font-weight:600;border:1px solid var(--jade-border);" if is_act else "color:var(--text-primary);"
        cnt = f'<span style="font-size:11px;color:{"var(--jade-deep)" if is_act else "var(--text-muted)"};font-weight:600">{count}</span>'
        nav_rows.append(f'''
        <div style="position:relative;display:flex;align-items:center;justify-content:space-between;padding:9px 12px;border-radius:12px;{bg}">
          <span style="display:flex;align-items:center;gap:10px;font-size:13.5px">{icon_html}<span>{label}</span></span>
          {cnt}
        </div>''')
    ver_tag = "V0.2 效率扩展" if v02 else "V0.1 核心闭环"
    return f'''
    <div class="lg-surface" style="position:relative;width:236px;margin:10px 0 10px 10px;border-radius:18px;padding:14px 12px;display:flex;flex-direction:column;justify-content:space-between;flex-shrink:0;">
      <span class="spec-badge" style="top:8px;right:8px">240pt 悬浮玻璃侧栏</span>
      <div>
        <div style="display:flex;align-items:center;justify-content:space-between;padding:2px 6px 14px 6px;">
          <div class="traffic-lights"><span class="tl red"></span><span class="tl yellow"></span><span class="tl green"></span></div>
          <span class="badge badge-jade" style="font-size:10px">{ver_tag}</span>
        </div>
        <div style="display:flex;align-items:center;gap:10px;padding:6px 8px 16px 8px;border-bottom:1px solid var(--border-soft);margin-bottom:12px;">
          <img src="{asset_url('assets/branding/app-icon/AppIcon.appiconset/app-icon-128@2x.png')}" style="width:36px;height:36px;border-radius:9px;box-shadow:0 3px 10px rgba(0,0,0,0.16)" />
          <div>
            <div style="font-size:15px;font-weight:700;line-height:20px;color:var(--text-primary)">织枢</div>
            <div style="font-size:11px;line-height:14px;color:var(--text-secondary)">WeavePivot</div>
          </div>
        </div>
        <div style="display:flex;flex-direction:column;gap:4px;">{"".join(nav_rows)}</div>
      </div>
      <div style="border-top:1px solid var(--border-soft);padding-top:10px;display:flex;flex-direction:column;gap:6px;">
        <div style="display:flex;align-items:center;justify-content:space-between;padding:8px 12px;border-radius:12px;{'background:var(--jade-soft-bg);font-weight:600;border:1px solid var(--jade-border);' if active=='settings' else ''}">
          <span style="display:flex;align-items:center;gap:10px;font-size:13.5px">{sf("settings", 16)}<span>偏好设置</span></span>
          <span class="kbd">⌘,</span>
        </div>
        <div style="padding:2px 12px;font-size:11px;color:var(--text-muted);display:flex;justify-content:space-between;">
          <span>本地离线运行</span><span>macOS 26+</span>
        </div>
      </div>
    </div>'''


def page_shell(title_zh: str, proto_id: str, req_ids: str, viewport_desc: str, theme: str, body_html: str, width: int = 1440, height: int = 880, a11y: str = "normal") -> str:
    return f'''<!DOCTYPE html>
<html lang="zh-CN" data-theme="{theme}" data-a11y="{a11y}">
<head>
<meta charset="UTF-8" />
<title>{proto_id} · {title_zh}</title>
<style>{CSS_TEXT}</style>
</head>
<body style="width:{width}px;height:{height}px;overflow:hidden;display:flex;flex-direction:column;justify-content:space-between;padding:18px 24px;">
  <div style="display:flex;align-items:center;justify-content:space-between;height:34px;padding:0 4px;">
    <div style="display:flex;align-items:center;gap:10px;">
      <span class="badge badge-jade" style="font-family:'SF Mono',monospace">{proto_id}</span>
      <span style="font-size:15px;font-weight:600;color:var(--text-primary)">{title_zh}</span>
      <span style="font-size:12px;color:var(--text-secondary)">关联需求：{req_ids}</span>
    </div>
    <div style="display:flex;align-items:center;gap:10px;font-size:11.5px;color:var(--text-secondary);">
      <span>视口规格：{viewport_desc}</span>
      <span>·</span>
      <span>设计规范：V2.0 液态青玉（Liquid Celadon Glass）</span>
    </div>
  </div>
  <div style="position:relative;flex:1;margin-top:10px;border-radius:20px;overflow:hidden;border:1px solid var(--border-soft);">
    {body_html}
  </div>
</body>
</html>'''
