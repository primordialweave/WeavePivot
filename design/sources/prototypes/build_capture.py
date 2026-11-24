from pathlib import Path
from common_ui import DESIGN_DIR, asset_url, menubar_html, page_shell, sf, wp


def _capture_region_body() -> str:
    bg = asset_url("assets/backgrounds/interface/background-ink-wash-light-wide.png")
    crop_bg = asset_url("assets/backgrounds/interface/background-celadon-light-window.png")
    return f'''
    <div style="position:relative;width:100%;height:100%;background:url('{bg}') center/cover;overflow:hidden;">
      {menubar_html(notch=True, dark_bar=True)}
      <!-- Dimmed Screen Mask -->
      <div style="position:absolute;inset:32px 0 0 0;background:rgba(10, 18, 16, 0.46);"></div>

      <!-- Top Keyboard Nudge Guidance Pill -->
      <div class="lg-pill" style="position:absolute;top:52px;left:50%;transform:translateX(-50%);padding:7px 18px;display:flex;align-items:center;gap:14px;font-size:12px;">
        <span style="font-weight:600;color:var(--jade-ink)">{sf("region",14)}区域截图框选（⇧⌘6）</span>
        <span style="color:var(--text-secondary)">方向键平移 · <span class="kbd">⇧+方向键</span> 缩放 · <span class="kbd">⌥</span> 1pt 步进 · <span class="kbd">Return</span> 确认 · <span class="kbd">Esc</span> 无残留取消</span>
      </div>

      <!-- Active Selection Crop Box -->
      <div style="position:absolute;left:250px;top:136px;width:760px;height:450px;border:2px solid #67D0B1;border-radius:4px;box-shadow:0 0 0 1px rgba(0,0,0,0.35), 0 24px 60px rgba(0,0,0,0.38);background:url('{crop_bg}') center/cover;">
        <!-- Dimension & Scale Readout Pill -->
        <div style="position:absolute;top:-32px;left:0;padding:4px 10px;border-radius:6px;background:#0E2620;color:#9EF5DC;font-family:'SF Mono',monospace;font-size:11.5px;font-weight:600;border:1px solid #4FB08E;">
          760 × 450 pt · 1520 × 900 px (@2x Display P3) · 原点 (250, 136)
        </div>
        <!-- 8 Resize Handles -->
        <span style="position:absolute;left:-5px;top:-5px;width:9px;height:9px;border-radius:50%;background:#FFF;border:2px solid #4FB08E"></span>
        <span style="position:absolute;right:-5px;top:-5px;width:9px;height:9px;border-radius:50%;background:#FFF;border:2px solid #4FB08E"></span>
        <span style="position:absolute;left:-5px;bottom:-5px;width:9px;height:9px;border-radius:50%;background:#FFF;border:2px solid #4FB08E"></span>
        <span style="position:absolute;right:-5px;bottom:-5px;width:9px;height:9px;border-radius:50%;background:#FFF;border:2px solid #4FB08E"></span>

        <!-- Sampled Content Inside Selection -->
        <div style="margin:36px;padding:24px;border-radius:16px;background:rgba(255,255,255,0.86);border:1px solid rgba(79,176,142,0.32);max-width:520px;">
          <div style="font-size:19px;font-weight:600;color:#173F35">织枢 WeavePivot · 跨显示器精确像素裁剪</div>
          <div style="font-size:13px;color:#3E5B55;margin-top:6px">ScreenCaptureKit sourceRect 采用显示器局部逻辑点，输出像素乘 pointPixelScale，支持负坐标外接屏与反向拖拽框选。</div>
        </div>

        <!-- Magnifier Loupe at Bottom-Right Corner -->
        <div style="position:absolute;right:-54px;bottom:-54px;width:104px;height:104px;border-radius:50%;border:3px solid #FFFFFF;box-shadow:0 10px 26px rgba(0,0,0,0.42);background:repeating-linear-gradient(0deg,rgba(103,208,177,0.22) 0 8px,transparent 8px 16px),repeating-linear-gradient(90deg,rgba(103,208,177,0.22) 0 8px,transparent 8px 16px),#173F35;display:flex;flex-direction:column;align-items:center;justify-content:flex-end;padding-bottom:8px;color:#FFF;font-size:10px;" class="mono">
          <span>X:1010 Y:586</span><span style="color:#9EF5DC">#67D0B1</span>
        </div>
      </div>

      <!-- Post-Capture Floating Liquid Glass Preview Action Bar -->
      <div class="lg-pill" style="position:absolute;left:250px;top:604px;padding:8px 14px;display:flex;align-items:center;gap:10px;">
        <span class="spec-badge" style="bottom:-22px;left:12px">截图后悬浮液态玻璃动作条 · currentHostOnly 本地复制保护</span>
        <span class="btn-secondary">{sf("copy",13)}复制到剪贴板 <span class="kbd">⌘C</span></span>
        <span class="btn-secondary">{sf("extract",13)}另存为 PNG… <span class="kbd">⌘S</span></span>
        <span class="btn-jade">{wp("capture-to-desk",16)}收入织台 <span class="kbd" style="background:rgba(255,255,255,0.45);color:#0D2620">Return</span></span>
        <div style="width:1px;height:18px;background:var(--border-strong)"></div>
        <span class="btn-secondary" style="color:var(--state-error)">{sf("close",12)}放弃 <span class="kbd">Esc</span></span>
      </div>
    </div>'''


def _capture_perm_ocr_body() -> str:
    crop_bg = asset_url("assets/backgrounds/interface/background-bamboo-light-card.png")
    return f'''
    <div style="width:100%;height:100%;padding:16px;background:var(--surface-canvas);display:grid;grid-template-columns:0.95fr 1.05fr;gap:16px;">
      <!-- Left: PermissionExplainer (CAP-01 / TC-CAP-02 Must) -->
      <div class="card-solid" style="padding:24px;display:flex;flex-direction:column;justify-content:space-between;">
        <div>
          <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:16px;">
            <span class="badge badge-warn">{sf("shield",12)}未授予或已撤回屏幕录制权限</span>
            <span class="badge badge-jade">CAP-01 / TC-CAP-02 · Must</span>
          </div>
          <div style="width:52px;height:52px;border-radius:16px;background:var(--jade-soft-bg);color:var(--jade-deep);display:flex;align-items:center;justify-content:center;margin-bottom:14px;">{sf("camera",24)}</div>
          <div style="font-size:21px;font-weight:600">需要「屏幕录制」权限以执行区域截图</div>
          <div style="font-size:13.5px;color:var(--text-secondary);margin-top:8px;">织枢遵循按需索权原则，绝不在启动时弹窗打扰。请放心授权：</div>
          <div style="margin-top:16px;display:flex;flex-direction:column;gap:10px;">
            <div style="padding:12px 14px;border-radius:12px;background:var(--surface-elevated);font-size:12.5px;">
              <b>1. 仅在您主动触发时单帧捕获</b>：仅当您按下 ⇧⌘6 或点击区域截图按钮时运行，零后台常驻录屏。
            </div>
            <div style="padding:12px 14px;border-radius:12px;background:var(--surface-elevated);font-size:12.5px;">
              <b>2. 100% 本机内存处理、零云端上传</b>：裁剪与可选 OCR 均在您的 Mac 本地离线完成，放弃截图即刻释放内存。
            </div>
            <div style="padding:12px 14px;border-radius:12px;background:var(--surface-elevated);font-size:12.5px;">
              <b>3. 随时可在系统设置撤回</b>：即使运行中途撤回权限，织枢也会安全回退至此引导页而绝不崩溃。
            </div>
          </div>
        </div>
        <div style="display:flex;justify-content:space-between;align-items:center;padding-top:16px;border-top:1px solid var(--border-soft);">
          <span class="btn-secondary">暂不截图 (Esc)</span>
          <div style="display:flex;gap:8px;">
            <span class="btn-secondary">{sf("retry",13)}已授权，重新检测</span>
            <span class="btn-jade">打开「系统设置 → 隐私与安全性」</span>
          </div>
        </div>
      </div>

      <!-- Right: Optional CAP-02 Local Vision OCR & Lightweight Annotation -->
      <div class="card-solid" style="padding:22px;display:flex;flex-direction:column;justify-content:space-between;">
        <div style="display:flex;justify-content:space-between;align-items:center;">
          <div>
            <div style="font-size:17px;font-weight:600">截图轻量标注与本地 Vision OCR 提取</div>
            <div style="font-size:12px;color:var(--text-secondary)">Apple Vision 框架端侧中英混排识别 · V0.1 Could 机会增强 / V0.2 完整交付</div>
          </div>
          <span class="badge badge-info">PROTO-CAP-02 · CAP-02</span>
        </div>

        <!-- Annotation Toolbar -->
        <div class="lg-pill" style="padding:6px 12px;display:flex;align-items:center;justify-content:space-between;margin:12px 0;">
          <div style="display:flex;align-items:center;gap:10px;">
            <span class="chip active" style="padding:4px 10px;font-size:12px">矩形框</span>
            <span class="chip" style="padding:4px 10px;font-size:12px">箭头</span>
            <span class="chip" style="padding:4px 10px;font-size:12px">{sf("annotate",13)}荧光笔</span>
            <span class="chip" style="padding:4px 10px;font-size:12px">马赛克打码</span>
            <span class="chip" style="padding:4px 10px;font-size:12px">文字批注</span>
          </div>
          <div style="display:flex;align-items:center;gap:6px;">
            <span style="width:16px;height:16px;border-radius:50%;background:#FF5F56;border:2px solid #FFF;box-shadow:0 0 0 1px #999"></span>
            <span style="width:16px;height:16px;border-radius:50%;background:#FFB400"></span>
            <span style="width:16px;height:16px;border-radius:50%;background:#4FB08E"></span>
          </div>
        </div>

        <div style="height:230px;border-radius:14px;background:url('{crop_bg}') center/cover;border:1px solid var(--border-soft);position:relative;padding:20px;">
          <div style="border:2px solid #FF5F56;border-radius:8px;padding:12px 16px;background:rgba(255,255,255,0.88);max-width:420px;">
            <div style="font-weight:600;color:#173F35">原初织界（Primordial Weave）</div>
            <div style="font-size:12.5px;color:#3E5B55;margin-top:4px">致力于将东方温润器物美学与现代原生系统工程结合。</div>
          </div>
          <span class="badge badge-jade" style="position:absolute;right:14px;bottom:14px;background:#0E2620;color:#9EF5DC">{sf("ocr",12)}已离线识别 2 行中英文（0.18s）</span>
        </div>

        <div style="margin-top:12px;padding:14px;border-radius:14px;background:var(--surface-elevated);border:1px solid var(--border-soft);display:flex;flex-direction:column;gap:8px;">
          <div style="display:flex;justify-content:space-between;align-items:center;">
            <span style="font-size:12.5px;font-weight:600;color:var(--jade-ink)">{sf("ocr",14)}提取文本预览（支持选中复制或一键转入织台）</span>
            <div style="display:flex;gap:6px;"><span class="btn-secondary" style="font-size:11.5px;padding:3px 10px">作为文本收入织台</span><span class="btn-jade" style="font-size:11.5px;padding:3px 10px">{sf("copy",12)}复制全文</span></div>
          </div>
          <div style="font-size:12.5px;color:var(--text-primary);">原初织界（Primordial Weave）致力于将东方温润器物美学与现代原生系统工程结合。</div>
        </div>
      </div>
    </div>'''


def generate_capture_screens() -> list[tuple[Path, int, int, str, str]]:
    out_dir = DESIGN_DIR / "prototypes" / "capture"
    out_dir.mkdir(parents=True, exist_ok=True)
    jobs = []
    h1 = page_shell(
        "区域截图精确框选器（⇧⌘6）、像素放大镜与悬浮液态玻璃预览动作条",
        "PROTO-CAP-01", "CAP-01, TC-CAP-01/03", "1440 × 840 pt (@2x 2880×1680 px)",
        "light", _capture_region_body(), 1440, 840
    )
    p1 = out_dir / "source-capture-region-and-preview.html"
    p1.write_text(h1, encoding="utf-8")
    jobs.append((p1, 1440, 840, str(out_dir / "prototype-capture-region-and-preview-v2@2x.png"), "PROTO-CAP-01"))

    h2 = page_shell(
        "屏幕录制权限拒绝/撤回引导卡（Must）与离线 Vision OCR / 轻量标注（Could/V0.2）",
        "PROTO-CAP-01 / CAP-02", "CAP-01, CAP-02, TC-CAP-02/04", "1440 × 820 pt (@2x 2880×1640 px)",
        "light", _capture_perm_ocr_body(), 1440, 820
    )
    p2 = out_dir / "source-capture-permission-and-ocr.html"
    p2.write_text(h2, encoding="utf-8")
    jobs.append((p2, 1440, 820, str(out_dir / "prototype-capture-permission-and-ocr-v2@2x.png"), "PROTO-CAP-02"))
    return jobs
