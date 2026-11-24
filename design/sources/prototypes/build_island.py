from pathlib import Path
from common_ui import DESIGN_DIR, MENU_SVG, asset_url, menubar_html, page_shell, sf, wp


def _island_states_body(theme: str) -> str:
    dark = theme == "dark"
    bg_img = asset_url(f"assets/backgrounds/interface/background-celadon-{'dark' if dark else 'light'}-wide.png")
    thumb_card = asset_url(f"assets/backgrounds/interface/background-ink-wash-{'dark' if dark else 'light'}-card.png")
    sub_bg = "rgba(14,22,20,0.62)" if dark else "rgba(255,255,255,0.64)"

    def stage_card(num: str, title: str, subtitle: str, timing: str, inner_html: str, h: int = 165) -> str:
        return f'''
        <div style="position:relative;height:{h}px;border-radius:16px;overflow:hidden;border:1px solid var(--border-soft);background:url('{bg_img}') center/cover no-repeat;display:flex;flex-direction:column;justify-content:space-between;">
          {inner_html}
          <div style="padding:8px 14px;background:{sub_bg};-webkit-backdrop-filter:blur(16px);border-top:0.5px solid var(--border-soft);display:flex;align-items:center;justify-content:space-between;z-index:10;">
            <div style="min-width:0;">
              <span style="font-size:13px;font-weight:600;color:var(--text-primary)">{num} {title}</span>
              <span style="margin-left:8px;font-size:11.5px;color:var(--text-secondary)">{subtitle}</span>
            </div>
            <span class="badge badge-jade mono" style="font-size:10.5px">{timing}</span>
          </div>
        </div>'''

    # ① Dormant: 185x32 flush inside physical notch
    s1 = stage_card(
        "① 静默态 (dormant)", "完全隐入物理刘海", "185×32pt 纯黑贴合顶框，零发光、零遮挡、零分离药丸", "0 ms · 常态隐身",
        menubar_html(notch=True, awake=False, dark_bar=dark)
        + '<span class="spec-badge" style="top:38px;left:50%;transform:translateX(-50%)">top=0 · 185×32pt 与硬件刘海重合</span>'
    )

    # ② Awake: 246x38 growing from top=0 with concave top ears & celadon rim
    s2 = stage_card(
        "② 悬停感知态 (awake)", "刘海向双翼微张唤醒", "自顶边一体微扩至 246×38pt，左翼现青玉微标，底缘 1pt 流光", "hoverWake · 150 ms",
        menubar_html(notch=True, awake=True, dark_bar=dark)
    )

    # ③ Compact: 446x68 growing directly out of top=0 physical notch!
    compact_island = f'''
      <div class="notch-fused-island" style="position:absolute;left:50%;top:0;transform:translateX(-50%);width:446px;height:70px;border-radius:0 0 18px 18px;padding:0 14px 8px 14px;display:flex;flex-direction:column;justify-content:space-between;z-index:40;">
        <span class="spec-badge" style="bottom:-22px;right:0">top=0 一体生长 446×70pt · 顶肩内凹圆角 R=12pt</span>
        <!-- Top 32pt Collar Fused with Physical Camera -->
        <div style="height:32px;display:grid;grid-template-columns:1fr 150px 1fr;align-items:center;font-size:11.5px;">
          <div style="display:flex;align-items:center;gap:6px;color:#9EF5DC;font-weight:600;">
            <span style="display:inline-flex;width:16px;height:14px;color:#67D0B1">{MENU_SVG}</span>
            <span>织岛速览</span>
          </div>
          <div style="display:flex;justify-content:center;align-items:center;"><span class="cam-lens"></span></div>
          <div style="display:flex;justify-content:flex-end;align-items:center;gap:6px;font-size:11px;color:#8EEAD0;">
            <span style="width:6px;height:6px;border-radius:50%;background:#67D0B1"></span>
            <span class="mono" style="font-size:11px">导出中 68%</span>
          </div>
        </div>
        <!-- Lower Integrated Quick Action Deck (Zero Gap!) -->
        <div style="display:flex;align-items:center;justify-content:space-between;gap:6px;">
          <span class="island-dark-pill">{sf("paste",12,"color:#7CE4C6")}剪贴板 <span class="kbd">⇧⌘V</span></span>
          <span class="island-dark-pill">{sf("region",12,"color:#7CE4C6")}区域截图 <span class="kbd">⇧⌘6</span></span>
          <span class="btn-jade" style="height:26px;padding:0 12px;font-size:11.5px">{wp("weave-desk",13)}打开织台 <span class="kbd">⇧⌘D</span></span>
        </div>
      </div>'''
    s3 = stage_card(
        "③ 轻量速览态 (compact)", "自刘海一体向下延伸", "顶带双翼环抱摄像头，下沿无缝承载快捷动作，绝不脱离刘海", "compactExpand · 220 ms",
        menubar_html(notch=True, dark_bar=dark, custom_island_html=compact_island, compact_crop=True)
    )

    # ④ Result: 452x42 Single-Band Horizontal Dynamic Island Wings around Camera!
    result_island = f'''
      <div class="notch-fused-island" style="position:absolute;left:50%;top:0;transform:translateX(-50%);width:456px;height:42px;border-radius:0 0 16px 16px;padding:0 12px;display:grid;grid-template-columns:1fr 140px 1fr;align-items:center;z-index:40;">
        <div style="display:flex;align-items:center;gap:6px;font-size:12px;font-weight:600;color:#EDF6F0;white-space:nowrap;">
          <span style="color:#30D158;display:inline-flex">{sf("success",15)}</span>
          <span>已收入织台</span>
        </div>
        <div style="display:flex;justify-content:center;align-items:center;"><span class="cam-lens"></span></div>
        <div style="display:flex;justify-content:flex-end;align-items:center;gap:6px;">
          <img src="{thumb_card}" style="width:28px;height:20px;border-radius:4px;object-fit:cover;border:1px solid rgba(255,255,255,0.28)" />
          <span class="island-dark-pill" style="height:24px;padding:0 8px;font-size:11px">复制</span>
          <span class="btn-jade" style="height:24px;padding:0 9px;font-size:11px">查看</span>
        </div>
      </div>'''
    s4 = stage_card(
        "④ 完成反馈态 (result)", "刘海双翼横向舒展提示", "左翼勾选确认、中央避让镜头、右翼缩略图一键操作", "completionHold · 600 ms",
        menubar_html(notch=True, dark_bar=dark, custom_island_html=result_island, compact_crop=True)
    )

    # ⑤ Expanded + Active Drag: 520x268 Unified Top-Bezel Notch Island!
    exp_island = f'''
      <div class="notch-fused-island" style="position:absolute;left:50%;top:0;transform:translateX(-50%);width:524px;border-radius:0 0 22px 22px;padding:0 16px 14px 16px;display:flex;flex-direction:column;gap:10px;z-index:40;">
        <span class="spec-badge" style="top:36px;right:14px">524pt 顶边一体融合 · 曜黑渐融青玉液态玻璃</span>
        <!-- Top 32pt Collar Hugging Camera -->
        <div style="height:32px;display:grid;grid-template-columns:1fr 165px 1fr;align-items:center;">
          <div style="display:flex;align-items:center;gap:7px;">
            <span style="display:inline-flex;width:17px;height:15px;color:#67D0B1">{MENU_SVG}</span>
            <span style="font-weight:600;font-size:13px;color:#EDF6F0">织岛 Weave Island</span>
          </div>
          <div style="display:flex;justify-content:center;align-items:center;"><span class="cam-lens"></span></div>
          <div style="display:flex;justify-content:flex-end;align-items:center;gap:8px;color:#94ACA8;font-size:11px;">
            <span style="color:#7CE4C6">缩略图 72%</span>
            <span class="kbd" style="background:rgba(255,255,255,0.10);color:#D4EFE6;border:none">Esc 收起</span>
            {sf("settings", 14, "color:#B7D4CC")}
          </div>
        </div>

        <!-- 4 Quick Action Tiles inside Obsidian-Celadon Body -->
        <div style="display:grid;grid-template-columns:repeat(4,1fr);gap:8px;">
          <div class="island-dark-tile" style="padding:8px 10px;display:flex;align-items:center;gap:8px;">{sf("paste",15,"color:#67D0B1")}<div><div style="font-size:12px;font-weight:600">剪贴板</div><div style="font-size:10px;color:#94ACA8">128 条历史</div></div></div>
          <div class="island-dark-tile" style="padding:8px 10px;display:flex;align-items:center;gap:8px;">{sf("region",15,"color:#67D0B1")}<div><div style="font-size:12px;font-weight:600">区域截图</div><div style="font-size:10px;color:#94ACA8">热键 ⇧⌘6</div></div></div>
          <div class="island-dark-tile" style="padding:8px 10px;display:flex;align-items:center;gap:8px;">{wp("quick-collect",16,"color:#67D0B1")}<div><div style="font-size:12px;font-weight:600">粘贴入台</div><div style="font-size:10px;color:#94ACA8">当前剪贴项</div></div></div>
          <div class="island-dark-tile" style="padding:8px 10px;display:flex;align-items:center;gap:8px;">{wp("weave-desk",16,"color:#67D0B1")}<div><div style="font-size:12px;font-weight:600">打开织台</div><div style="font-size:10px;color:#94ACA8">24 项暂存</div></div></div>
        </div>

        <!-- 3 Recent Material Cards -->
        <div style="display:grid;grid-template-columns:repeat(3,1fr);gap:8px;">
          <div class="island-dark-tile" style="padding:8px 10px;font-size:11.5px;"><div style="font-weight:600;margin-bottom:2px">截图_架构评审.png</div><div style="font-size:10.5px;color:#94ACA8">1920×1080 · 2 分钟前</div></div>
          <div class="island-dark-tile" style="padding:8px 10px;font-size:11.5px;"><div class="mono" style="font-size:11px;font-weight:600;margin-bottom:2px;color:#9EF5DC">func placement(...)</div><div style="font-size:10.5px;color:#94ACA8">Swift 代码 · 5 分钟前</div></div>
          <div class="island-dark-tile" style="padding:8px 10px;font-size:11.5px;"><div style="font-weight:600;margin-bottom:2px">视觉资产规范_V2.pdf</div><div style="font-size:10.5px;color:#94ACA8">外部引用 · 8.3 MB</div></div>
        </div>

        <!-- Integrated Celadon Drop Target -->
        <div style="border:1.5px dashed #67D0B1;border-radius:13px;padding:9px 12px;background:rgba(103,208,177,0.13);display:flex;align-items:center;justify-content:space-between;gap:8px;">
          <div style="display:flex;align-items:center;gap:8px;font-size:12px;font-weight:600;color:#D4EFE6;">
            {wp("quick-collect",17,"color:#67D0B1")}<span>松手将文件收入织台（拖拽悬停期间锁定不自动收起）</span>
          </div>
          <span class="badge badge-jade" style="background:rgba(103,208,177,0.22);color:#9EF5DC">保护原文件</span>
        </div>
      </div>'''
    s5 = stage_card(
        "⑤ 完整展开与拖放态 (expanded + activeDrag)", "从刘海连续长出的曜黑青玉工作舱", "顶部纯黑无缝消隐硬件缺口，下部折射桌面光影承载暂存与拖放", "fullExpand · 280 ms",
        menubar_html(notch=True, dark_bar=dark, custom_island_html=exp_island, compact_crop=True), h=405
    )

    # ⑥ Error: 472x166 Unified Top-Bezel Notch Error Panel!
    err_island = f'''
      <div class="notch-fused-island" style="position:absolute;left:50%;top:0;transform:translateX(-50%);width:472px;border-radius:0 0 20px 20px;padding:0 16px 14px 16px;display:flex;flex-direction:column;gap:10px;box-shadow:0 18px 44px rgba(0,0,0,0.45), inset 0 -1px 0 rgba(255,105,97,0.55), inset 1px 0 0 rgba(255,105,97,0.28), inset -1px 0 0 rgba(255,105,97,0.28);z-index:40;">
        <div style="height:32px;display:grid;grid-template-columns:1fr 150px 1fr;align-items:center;font-size:11.5px;">
          <span style="color:#FF8A84;font-weight:600;display:flex;align-items:center;gap:5px">{sf("warning",13)}权限未就绪</span>
          <div style="display:flex;justify-content:center;align-items:center;"><span class="cam-lens"></span></div>
          <div style="display:flex;justify-content:flex-end;"><span class="kbd" style="background:rgba(255,255,255,0.10);color:#D4EFE6;border:none">Esc 收回刘海</span></div>
        </div>
        <div style="font-size:13.5px;font-weight:600;color:#FFFFFF">屏幕录制权限尚未开启，区域截图已取消</div>
        <div style="font-size:11.5px;line-height:17px;color:#B5C9C4">织枢仅在您主动按下 ⇧⌘6 时于本机内存单帧裁剪选区，绝不后台录屏或上传图像。</div>
        <div style="display:flex;justify-content:flex-end;gap:8px;padding-top:2px;">
          <span class="island-dark-pill" style="height:28px;padding:0 12px">稍后处理</span>
          <span class="btn-jade" style="height:28px;padding:0 14px;font-size:12px">打开系统设置并授权</span>
        </div>
      </div>'''
    s6 = stage_card(
        "⑥ 异常恢复态 (error)", "刘海一体延展异常引导", "同样从刘海无缝伸出，持久保留恢复入口直至用户确认或按 Esc 收回", "持久保留 · 无闪退",
        menubar_html(notch=True, dark_bar=dark, custom_island_html=err_island, compact_crop=True), h=405
    )

    return f'''
    <div style="width:100%;height:100%;padding:14px;background:var(--surface-canvas);display:flex;flex-direction:column;gap:12px;">
      <div style="display:grid;grid-template-columns:1fr 1fr;gap:12px;">{s1}{s2}</div>
      <div style="display:grid;grid-template-columns:1fr 1fr;gap:12px;">{s3}{s4}</div>
      <div style="display:grid;grid-template-columns:1.12fr 0.88fr;gap:12px;flex:1;">{s5}{s6}</div>
    </div>'''


def _island_fallbacks_body() -> str:
    bg_l = asset_url("assets/backgrounds/interface/background-ink-wash-light-wide.png")

    fused_pause = f'''
      <div class="notch-fused-island" style="position:absolute;left:50%;top:0;transform:translateX(-50%);width:436px;height:42px;border-radius:0 0 16px 16px;padding:0 12px;display:grid;grid-template-columns:1fr 145px 1fr;align-items:center;z-index:40;">
        <span style="color:#FFD60A;font-size:11.5px;font-weight:600;display:flex;align-items:center;gap:5px;white-space:nowrap">{sf("pause",11)}记录已暂停 14:20</span>
        <div style="display:flex;justify-content:center;align-items:center;"><span class="cam-lens"></span></div>
        <div style="display:flex;justify-content:flex-end;gap:6px;">
          <span class="island-dark-pill" style="height:24px;padding:0 9px;font-size:11px">立即恢复</span>
          <span class="btn-jade" style="height:24px;padding:0 9px;font-size:11px">织台</span>
        </div>
      </div>'''

    fused_a11y = f'''
      <div class="notch-fused-island" style="position:absolute;left:50%;top:0;transform:translateX(-50%);width:456px;height:66px;background:#0A1412 !important;-webkit-backdrop-filter:none !important;border-bottom:2px solid #7CE0C2;border-left:2px solid #7CE0C2;border-right:2px solid #7CE0C2;padding:0 14px 8px 14px;display:flex;flex-direction:column;justify-content:space-between;z-index:40;">
        <div style="height:30px;display:grid;grid-template-columns:1fr 150px 1fr;align-items:center;font-size:11.5px;font-weight:700;color:#FFFFFF;">
          <span>高对比实底融合</span>
          <div style="display:flex;justify-content:center;"><span class="cam-lens"></span></div>
          <span style="text-align:right;color:#9EF5DC">对比度 ≥ 9:1</span>
        </div>
        <div style="display:flex;justify-content:space-between;gap:8px;">
          <span class="island-dark-pill" style="background:#162925;border:1.5px solid #9EF5DC;font-weight:600">剪贴板 ⇧⌘V</span>
          <span class="island-dark-pill" style="background:#162925;border:1.5px solid #9EF5DC;font-weight:600">区域截图 ⇧⌘6</span>
          <span class="btn-jade" style="height:26px;border:1.5px solid #FFFFFF">打开织台</span>
        </div>
      </div>'''

    return f'''
    <div style="width:100%;height:100%;padding:16px;background:var(--surface-canvas);display:grid;grid-template-rows:repeat(3,1fr);gap:14px;">
      <!-- Row A: Side-by-side comparison of Notched Fused vs Notchless External Monitor Fallback -->
      <div style="display:grid;grid-template-columns:1fr 1fr;gap:14px;">
        <div style="border-radius:16px;overflow:hidden;border:1px solid var(--border-soft);background:url('{bg_l}') center/cover;display:flex;flex-direction:column;justify-content:space-between;">
          {menubar_html(notch=True, dark_bar=False, custom_island_html=fused_pause, compact_crop=True)}
          <div style="padding:8px 14px;background:rgba(255,255,255,0.76);-webkit-backdrop-filter:blur(12px);display:flex;justify-content:space-between;align-items:center;font-size:12px;">
            <span><b>A1 · 有刘海内置屏（notchFused）</b>：始终紧贴顶框与物理刘海一体融合生长</span>
            <span class="badge badge-jade">TC-ISL-01</span>
          </div>
        </div>
        <div style="border-radius:16px;overflow:hidden;border:1px solid var(--border-soft);background:url('{bg_l}') center/cover;display:flex;flex-direction:column;justify-content:space-between;">
          <div>
            {menubar_html(notch=False, dark_bar=False)}
            <div class="lg-pill" style="margin:8px auto 0 auto;width:410px;height:40px;padding:0 12px;display:flex;align-items:center;justify-content:space-between;">
              <div style="display:flex;align-items:center;gap:7px;"><span style="display:inline-flex;width:17px;height:15px;color:var(--jade-deep)">{MENU_SVG}</span><span style="font-weight:600;font-size:12.5px">外接无刘海屏胶囊降级</span></div>
              <div style="display:flex;gap:6px;"><span class="btn-secondary" style="height:26px;padding:0 9px;font-size:11.5px">剪贴板</span><span class="btn-jade" style="height:26px;padding:0 10px;font-size:11.5px">截图 ⇧⌘6</span></div>
            </div>
          </div>
          <div style="padding:8px 14px;background:rgba(255,255,255,0.76);-webkit-backdrop-filter:blur(12px);display:flex;justify-content:space-between;align-items:center;font-size:12px;">
            <span><b>A2 · 无刘海外接显示器（detachedCapsule）</b>：仅在无硬件刘海屏采用菜单栏下独立胶囊</span>
            <span class="badge badge-jade">TC-ISL-03</span>
          </div>
        </div>
      </div>

      <!-- Row B: Crowded Menu Bar Width Clamping while Still Fused with Notch -->
      <div style="border-radius:16px;overflow:hidden;border:1px solid var(--border-soft);background:url('{bg_l}') center/cover;display:flex;flex-direction:column;justify-content:space-between;">
        {menubar_html(notch=True, crowded=True, paused=True, dark_bar=False, custom_island_html=fused_pause)}
        <div style="padding:8px 16px;background:rgba(255,255,255,0.76);-webkit-backdrop-filter:blur(12px);display:flex;justify-content:space-between;align-items:center;font-size:12.5px;">
          <span><b>场景 B · 高密度菜单栏下的刘海一体融合钳制</b>：保持 top=0 与刘海无缝融合，同时根据左右菜单空闲区安全钳制双翼宽度，按 Esc 即刻缩回 185pt 刘海内</span>
          <span class="badge badge-jade">TC-ISL-05 · Must</span>
        </div>
      </div>

      <!-- Row C: Reduce Transparency + High Contrast while Still Fused with Notch -->
      <div style="border-radius:16px;overflow:hidden;border:1.5px solid var(--border-strong);background:#E4EFEA;display:flex;flex-direction:column;justify-content:space-between;">
        {menubar_html(notch=True, dark_bar=False, custom_island_html=fused_a11y)}
        <div style="padding:8px 16px;background:#DCECE7;border-top:1px solid #8A9995;display:flex;justify-content:space-between;align-items:center;font-size:12.5px;">
          <span><b>场景 C · 开启「降低透明度 + 增加对比度」无障碍融合态</b>：依然与刘海顶边一体相连，关闭动态折射模糊，切换为纯实心曜黑墨玉底与高对比青玉边框</span>
          <span class="badge badge-jade">TC-A11Y-02 · Must</span>
        </div>
      </div>
    </div>'''


def generate_island_screens() -> list[tuple[Path, int, int, str, str]]:
    out_dir = DESIGN_DIR / "prototypes" / "island"
    out_dir.mkdir(parents=True, exist_ok=True)
    jobs = []
    for theme, suffix in [("light", "light"), ("dark", "dark")]:
        html = page_shell(
            f"织岛 Weave Island 全状态刘海一体化融合原型（{'浅色桌面' if theme=='light' else '深色桌面'}）",
            "PROTO-ISL-01", "ISL-01, ISL-02, ISL-03", "1440 × 860 pt (@2x 2880×1720 px)",
            theme, _island_states_body(theme), 1440, 860
        )
        html_path = out_dir / f"source-island-states-{suffix}.html"
        html_path.write_text(html, encoding="utf-8")
        jobs.append((html_path, 1440, 860, str(out_dir / f"prototype-island-states-{suffix}-v2@2x.png"), "PROTO-ISL-01"))

    fb_html = page_shell(
        "织岛刘海融合 vs 无刘海外接屏胶囊降级、菜单钳制与高对比无障碍对照",
        "PROTO-ISL-02", "ISL-01, A11Y-01", "1440 × 820 pt (@2x 2880×1640 px)",
        "light", _island_fallbacks_body(), 1440, 820
    )
    fb_path = out_dir / "source-island-fallbacks.html"
    fb_path.write_text(fb_html, encoding="utf-8")
    jobs.append((fb_path, 1440, 820, str(out_dir / "prototype-island-fallbacks-v2@2x.png"), "PROTO-ISL-02"))
    return jobs
