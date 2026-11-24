from pathlib import Path
from common_ui import DESIGN_DIR, asset_url, page_shell, sf, sidebar_html, wp


def _desk_hub_body(theme: str) -> str:
    dark = theme == "dark"
    desk_bg = asset_url(f"assets/backgrounds/interface/background-celadon-{'dark' if dark else 'light'}-wide.png")
    thumb_1 = asset_url(f"assets/backgrounds/interface/background-ink-wash-{'dark' if dark else 'light'}-card.png")
    thumb_2 = asset_url(f"assets/backgrounds/interface/background-bamboo-{'dark' if dark else 'light'}-card.png")

    cards_html = f'''
      <div class="card-solid card-selected" style="padding:10px;display:flex;flex-direction:column;gap:8px;position:relative;">
        <div style="position:relative;height:122px;border-radius:10px;overflow:hidden;background:url('{thumb_1}') center/cover;">
          <span class="badge badge-jade" style="position:absolute;left:8px;top:8px;background:rgba(15,38,32,0.72);color:#9EF5DC;-webkit-backdrop-filter:blur(8px)">自有截图缓存</span>
          <span style="position:absolute;right:8px;top:8px;width:22px;height:22px;border-radius:50%;background:var(--jade-primary);color:#0D2620;display:flex;align-items:center;justify-content:center">{sf("check",12)}</span>
        </div>
        <div>
          <div style="font-size:13.5px;font-weight:600;display:flex;justify-content:space-between;align-items:center;"><span>区域截图_2026-11-18_1402.png</span>{sf("pinFill",13,"color:var(--jade-deep)")}</div>
          <div style="font-size:11.5px;color:var(--text-secondary);display:flex;justify-content:space-between;margin-top:2px;"><span>1920 × 1080 · 2.4 MB</span><span>2 分钟前</span></div>
        </div>
      </div>

      <div class="card-solid card-selected" style="padding:12px;display:flex;flex-direction:column;justify-content:space-between;position:relative;">
        <div>
          <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:8px;">
            <span class="badge badge-info">{sf("code",12)}Swift 代码片段</span>
            <span style="width:22px;height:22px;border-radius:50%;background:var(--jade-primary);color:#0D2620;display:flex;align-items:center;justify-content:center">{sf("check",12)}</span>
          </div>
          <pre class="mono" style="font-size:11.5px;line-height:17px;padding:10px;border-radius:10px;background:var(--surface-elevated);color:var(--text-primary);overflow:hidden;">GlassEffectContainer(spacing: 12) {{
  FilterChipBar(selection: $filter)
    .glassEffect(.regular, in: .capsule)
}}</pre>
        </div>
        <div style="font-size:11.5px;color:var(--text-secondary);display:flex;justify-content:space-between;margin-top:8px;"><span>164 字符 · 来自 Xcode</span><span>6 分钟前</span></div>
      </div>

      <div class="card-solid card-selected" style="padding:12px;display:flex;flex-direction:column;justify-content:space-between;">
        <div>
          <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:10px;">
            <span class="badge badge-jade">{sf("doc",12)}外部文件引用 · 原件保护</span>
            <span style="width:22px;height:22px;border-radius:50%;background:var(--jade-primary);color:#0D2620;display:flex;align-items:center;justify-content:center">{sf("check",12)}</span>
          </div>
          <div style="height:82px;border-radius:10px;background:var(--surface-elevated);display:flex;align-items:center;gap:12px;padding:0 14px;">
            <div style="width:42px;height:48px;border-radius:8px;background:var(--state-error-bg);color:var(--state-error);display:flex;align-items:center;justify-content:center;font-weight:700;font-size:12px;">PDF</div>
            <div>
              <div style="font-size:13.5px;font-weight:600">织枢产品架构定稿_V2.0.pdf</div>
              <div style="font-size:11.5px;color:var(--text-secondary)">~/Documents/WeavePivot/ · 8.3 MB</div>
            </div>
          </div>
        </div>
        <div style="font-size:11.5px;color:var(--text-secondary);display:flex;justify-content:space-between;margin-top:8px;"><span>仅存 Bookmark 引用（0 字节拷贝）</span><span>12 分钟前</span></div>
      </div>

      <div class="card-solid" style="padding:10px;display:flex;flex-direction:column;gap:8px;">
        <div style="height:122px;border-radius:10px;overflow:hidden;background:url('{thumb_2}') center/cover;position:relative;">
          <span class="badge badge-jade" style="position:absolute;left:8px;top:8px;background:rgba(15,38,32,0.68);color:#9EF5DC">外部图像引用</span>
        </div>
        <div>
          <div style="font-size:13.5px;font-weight:600">竹影留白_空状态参考母图.png</div>
          <div style="font-size:11.5px;color:var(--text-secondary);display:flex;justify-content:space-between;margin-top:2px;"><span>1586 × 992 · Display P3</span><span>25 分钟前</span></div>
        </div>
      </div>

      <div class="card-solid" style="padding:12px;display:flex;flex-direction:column;justify-content:space-between;">
        <div>
          <span class="badge badge-info">{sf("link",12)}网页链接</span>
          <div style="margin-top:10px;padding:12px;border-radius:10px;background:var(--surface-elevated);">
            <div style="font-size:13.5px;font-weight:600">Apple Human Interface Guidelines — Liquid Glass</div>
            <div style="font-size:11.5px;color:var(--jade-deep);margin-top:4px">https://developer.apple.com/design/human-interface-guidelines</div>
          </div>
        </div>
        <div style="font-size:11.5px;color:var(--text-secondary);display:flex;justify-content:space-between;"><span>Safari 采集</span><span>1 小时前</span></div>
      </div>

      <div class="card-solid" style="padding:12px;display:flex;flex-direction:column;justify-content:space-between;border:1px dashed var(--state-warning);">
        <div>
          <span class="badge badge-warn">{sf("warning",12)}源文件已移动或重命名</span>
          <div style="margin-top:10px;font-size:13.5px;font-weight:600">品牌标志矢量源_旧路径.svg</div>
          <div style="font-size:11.5px;color:var(--text-secondary);margin-top:4px">原外部路径不可访问。织枢不会静默删除记录，您可重新定位或安全移除该引用。</div>
        </div>
        <div style="display:flex;gap:8px;margin-top:8px;">
          <span class="btn-secondary" style="font-size:11.5px;padding:4px 10px">{sf("folder",12)}重新定位文件…</span>
          <span class="btn-secondary" style="font-size:11.5px;padding:4px 10px">移除引用</span>
        </div>
      </div>'''

    return f'''
    <div style="width:100%;height:100%;background:url('{desk_bg}') center/cover;display:flex;align-items:center;justify-content:center;padding:18px;">
      <div style="position:relative;width:1280px;height:760px;border-radius:22px;background:var(--win-shell-bg);box-shadow:var(--win-shadow);display:flex;overflow:hidden;">
        <span class="spec-badge" style="top:8px;left:265px">主窗口推荐尺寸 1280 × 800 pt (最小 1024 × 640 pt) · 同心圆角 R=22pt</span>
        {sidebar_html(active="desk", v02=False)}
        <div style="flex:1;position:relative;display:flex;flex-direction:column;padding:14px 20px 18px 18px;background:var(--surface-canvas);">
          <div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:12px;">
            <div>
              <div style="font-size:24px;line-height:32px;font-weight:600">织台 <span style="font-size:14px;font-weight:400;color:var(--text-secondary);margin-left:6px">Weave Desk · 统一临时素材承载席</span></div>
            </div>
            <div style="display:flex;align-items:center;gap:8px;">
              <span class="btn-secondary">{wp("quick-collect",15)}粘贴入台 <span class="kbd">⌘V</span></span>
              <span class="btn-jade">{sf("region",14)}区域截图入台 <span class="kbd">⇧⌘6</span></span>
            </div>
          </div>

          <!-- Layer 1: Floating Liquid Glass Filter & Search Bar -->
          <div class="lg-pill" style="position:relative;padding:6px 10px;display:flex;align-items:center;justify-content:space-between;margin-bottom:16px;">
            <span class="spec-badge" style="top:-18px;left:14px">第 1 层：GlassEffectContainer 悬浮胶囊栏</span>
            <div style="display:flex;align-items:center;gap:4px;">
              <span class="chip active">全部 24</span>
              <span class="chip">图片 9</span>
              <span class="chip">文本 7</span>
              <span class="chip">文件 5</span>
              <span class="chip">链接 3</span>
            </div>
            <div style="display:flex;align-items:center;gap:10px;">
              <div style="display:flex;align-items:center;gap:6px;padding:5px 12px;border-radius:999px;background:var(--surface-card);border:1px solid var(--border-soft);width:248px;font-size:12.5px;color:var(--text-secondary);">
                {sf("search",13)}<span style="flex:1">搜索素材标题、正文或来源…</span><span class="kbd">⌘F</span>
              </div>
              <div style="display:flex;padding:3px;border-radius:999px;background:var(--surface-elevated);border:1px solid var(--border-soft);">
                <span style="padding:4px 8px;border-radius:999px;background:var(--surface-card);display:inline-flex">{sf("grid",14)}</span>
                <span style="padding:4px 8px;display:inline-flex;color:var(--text-secondary)">{sf("list",14)}</span>
              </div>
            </div>
          </div>

          <!-- Layer 2: Solid Readable Asset Grid (Zero Glass-on-Glass) -->
          <div style="position:relative;display:grid;grid-template-columns:repeat(3,1fr);gap:14px;flex:1;align-content:start;">
            <span class="spec-badge" style="top:-12px;right:4px">第 2 层：高可读实底卡片 R=16pt · 间距 16pt</span>
            {cards_html}
          </div>

          <!-- Layer 1: Floating Liquid Glass Batch Action Bar -->
          <div class="lg-pill" style="position:absolute;bottom:16px;left:50%;transform:translateX(-50%);width:max-content;padding:8px 16px;display:flex;align-items:center;gap:14px;">
            <span style="display:flex;align-items:center;gap:6px;font-size:13px;font-weight:600;color:var(--jade-ink);white-space:nowrap">{sf("success",15,"color:var(--jade-primary)")}已选择 3 项素材（支持直接拖出）</span>
            <div style="width:1px;height:18px;background:var(--border-strong);flex-shrink:0"></div>
            <div style="display:flex;align-items:center;gap:8px;">
              <span class="btn-secondary">{sf("copy",13)}复制 <span class="kbd">⌘C</span></span>
              <span class="btn-secondary">{sf("export",13)}导出到文件夹…</span>
              <span class="btn-secondary">{sf("pin",13)}固定</span>
              <span class="btn-danger">{sf("trash",13)}移出织台（保留原文件）</span>
            </div>
          </div>
        </div>
      </div>
    </div>'''


def _desk_states_body() -> str:
    bamboo_bg = asset_url("assets/backgrounds/interface/background-bamboo-light-window.png")
    ruyi_svg = asset_url("assets/patterns/eastern/pattern-ruyi-cloud-light@2x.png")
    return f'''
    <div style="width:100%;height:100%;padding:16px;background:var(--surface-canvas);display:grid;grid-template-columns:1.05fr 0.95fr;gap:16px;">
      <!-- Left: List View -->
      <div class="card-solid" style="padding:18px;display:flex;flex-direction:column;gap:12px;">
        <div style="display:flex;justify-content:space-between;align-items:center;">
          <div><div style="font-size:17px;font-weight:600">A · 织台高密度列表视图（List View）</div><div style="font-size:12px;color:var(--text-secondary)">适合大批量文件与长代码快速扫读，支持 Shift 连续多选与空格键快速预览</div></div>
          <span class="badge badge-jade">DESK-02 · Should</span>
        </div>
        <div style="display:flex;flex-direction:column;gap:8px;margin-top:4px;">
          <div class="card-solid card-selected" style="border-radius:12px;padding:10px 14px;display:flex;align-items:center;justify-content:space-between;">
            <div style="display:flex;align-items:center;gap:12px;">{sf("photo",18,"color:var(--jade-deep)")}<div><div style="font-weight:600;font-size:13px">区域截图_织岛像素对齐核验.png</div><div style="font-size:11.5px;color:var(--text-secondary)">PNG 图像 · 1360×840 · 自有缓存 612 KB</div></div></div>
            <div style="display:flex;align-items:center;gap:8px;"><span class="badge badge-jade">已固定</span><span class="kbd">Space 预览</span></div>
          </div>
          <div class="card-solid" style="border-radius:12px;padding:10px 14px;display:flex;align-items:center;justify-content:space-between;">
            <div style="display:flex;align-items:center;gap:12px;">{sf("doc",18,"color:var(--jade-deep)")}<div><div style="font-weight:600;font-size:13px">WeavePivot-DesignTokens-V2.json</div><div style="font-size:11.5px;color:var(--text-secondary)">外部文件引用 · ~/will/WeavePivot/design/ · 24 KB</div></div></div>
            <span class="btn-secondary" style="font-size:11.5px;padding:3px 9px">{sf("reveal",12)}在 Finder 中显示</span>
          </div>
          <div class="card-solid" style="border-radius:12px;padding:10px 14px;display:flex;align-items:center;justify-content:space-between;">
            <div style="display:flex;align-items:center;gap:12px;">{sf("code",18,"color:var(--state-info)")}<div><div class="mono" style="font-weight:600;font-size:12.5px">xcodebuild -project WeavePivot.xcodeproj -scheme WeavePivot</div><div style="font-size:11.5px;color:var(--text-secondary)">纯文本命令 · 92 字符 · 来自终端</div></div></div>
            <span class="btn-secondary" style="font-size:11.5px;padding:3px 9px">{sf("copy",12)}复制</span>
          </div>
          <div class="card-solid" style="border-radius:12px;padding:10px 14px;border:1px dashed var(--state-warning);display:flex;align-items:center;justify-content:space-between;">
            <div style="display:flex;align-items:center;gap:12px;">{sf("warning",18,"color:var(--state-warning)")}<div><div style="font-weight:600;font-size:13px">外接移动硬盘_参考视频.mov</div><div style="font-size:11.5px;color:var(--state-warning)">外部卷未挂载 · 源文件暂时不可访问</div></div></div>
            <span class="btn-secondary" style="font-size:11.5px;padding:3px 9px">重新定位…</span>
          </div>
        </div>
        <!-- Active Drag Target -->
        <div style="margin-top:auto;border:2px dashed var(--jade-hover);border-radius:16px;padding:18px;background:var(--jade-soft-bg);display:flex;align-items:center;justify-content:space-between;">
          <div style="display:flex;align-items:center;gap:12px;">
            <div style="width:40px;height:40px;border-radius:12px;background:var(--jade-primary);color:#0D2620;display:flex;align-items:center;justify-content:center">{wp("quick-collect",22)}</div>
            <div>
              <div style="font-size:14px;font-weight:600;color:var(--jade-ink)">C · 拖入有效素材高亮接收态（Drop Target）</div>
              <div style="font-size:12px;color:var(--text-secondary)">已识别 4 个本地文件（public.file-url）· 松手建立非破坏性引用</div>
            </div>
          </div>
          <span class="badge badge-jade">DESK-01 · Must</span>
        </div>
      </div>

      <!-- Right: Empty State using Batch 02 Bamboo Background & Batch 01 Ruyi Cloud -->
      <div class="card-solid" style="position:relative;overflow:hidden;background:url('{bamboo_bg}') center/cover;padding:28px;display:flex;flex-direction:column;justify-content:space-between;">
        <div style="display:flex;justify-content:space-between;align-items:center;">
          <span class="badge badge-jade">B · 初始空状态（叠加 Batch 02 竹影留白背景）</span>
          <span class="badge badge-jade">AST-BG-01 + AST-PAT-01</span>
        </div>
        <div style="max-width:410px;margin:auto 0;padding-left:12px;">
          <div style="width:52px;height:52px;border-radius:16px;background:rgba(255,255,255,0.82);border:1px solid var(--jade-border);display:flex;align-items:center;justify-content:center;color:var(--jade-deep);margin-bottom:16px;">{wp("weave-desk",28)}</div>
          <div style="font-size:22px;line-height:30px;font-weight:600;color:#173F35">织台尚无暂存素材</div>
          <div style="font-size:13.5px;line-height:22px;color:#3E5B55;margin-top:8px;">您可以将 Finder 文件、网页图片或选中文本直接拖入此处与屏幕顶部织岛，或使用快捷键随时捕捉灵感。外部原始文件始终安全保留在原位置。</div>
          <div style="display:flex;gap:10px;margin-top:20px;">
            <span class="btn-jade">{sf("region",14)}发起区域截图 <span class="kbd" style="background:rgba(255,255,255,0.45);color:#0D2620">⇧⌘6</span></span>
            <span class="btn-secondary" style="background:rgba(255,255,255,0.82)">从剪贴板导入 <span class="kbd">⇧⌘V</span></span>
          </div>
        </div>
        <img src="{ruyi_svg}" style="position:absolute;right:18px;bottom:14px;width:170px;opacity:0.75;pointer-events:none" />
        <div style="font-size:11.5px;color:#4C6B64;">文字排布严格遵循 Batch 02 预设左侧安全留白区（x = 8%–56% · 字色 #173F35）</div>
      </div>
    </div>'''


def generate_desk_screens() -> list[tuple[Path, int, int, str, str]]:
    out_dir = DESIGN_DIR / "prototypes" / "desk"
    out_dir.mkdir(parents=True, exist_ok=True)
    jobs = []
    for theme, suffix in [("light", "grid-multiselect-light"), ("dark", "grid-dark")]:
        html = page_shell(
            f"织枢主窗口与织台 Weave Desk 网格多选工作区（{'浅色' if theme=='light' else '深色'}）",
            "PROTO-DESK-01", "CORE-01, DESK-01, DESK-02, ADR-014/015", "1440 × 880 pt (内含 1280×760 主窗口 @2x)",
            theme, _desk_hub_body(theme), 1440, 880
        )
        p = out_dir / f"source-desk-{suffix}.html"
        p.write_text(html, encoding="utf-8")
        jobs.append((p, 1440, 880, str(out_dir / f"prototype-desk-{suffix}-v2@2x.png"), "PROTO-DESK-01"))

    st_html = page_shell(
        "织台列表视图、竹影留白空状态、拖放高亮与外部源文件缺失恢复态",
        "PROTO-DESK-01", "DESK-01, DESK-02, DATA-01", "1440 × 840 pt (@2x 2880×1680 px)",
        "light", _desk_states_body(), 1440, 840
    )
    sp = out_dir / "source-desk-list-empty-drop.html"
    sp.write_text(st_html, encoding="utf-8")
    jobs.append((sp, 1440, 840, str(out_dir / "prototype-desk-list-empty-drop-light-v2@2x.png"), "PROTO-DESK-01"))
    return jobs
