from pathlib import Path
from common_ui import DESIGN_DIR, asset_url, page_shell, sf, sidebar_html, wp


def _clipboard_light_body() -> str:
    bg = asset_url("assets/backgrounds/interface/background-ink-wash-light-wide.png")
    img_card = asset_url("assets/backgrounds/interface/background-celadon-light-card.png")
    return f'''
    <div style="width:100%;height:100%;background:url('{bg}') center/cover;padding:18px;display:grid;grid-template-columns:minmax(0,0.65fr) minmax(0,1.35fr);gap:16px;align-items:center;">
      <!-- Left: Quick Floating Overlay (⇧⌘V) -->
      <div class="lg-surface" style="height:756px;border-radius:22px;padding:14px;display:flex;flex-direction:column;gap:10px;position:relative;">
        <span class="spec-badge" style="top:8px;right:12px">轻量悬浮快取窗 480×756pt · ⇧⌘V</span>
        <div style="display:flex;align-items:center;justify-content:space-between;padding:2px 4px;">
          <div style="display:flex;align-items:center;gap:8px;"><span style="color:var(--jade-deep)">{sf("paste",16)}</span><span style="font-weight:600;font-size:14.5px">剪贴板快取</span><span class="badge badge-jade">30天 / 500条保护中</span></div>
          <span class="kbd">Esc 关闭</span>
        </div>
        <div style="display:flex;align-items:center;gap:8px;padding:8px 12px;border-radius:12px;background:var(--surface-card);border:1.5px solid var(--jade-hover);">
          {sf("search",14,"color:var(--jade-deep)")}<span style="flex:1;font-size:13px;font-weight:500">搜索剪贴板全文、域名或类型…</span><span class="kbd">⌘F</span>
        </div>
        <div style="display:flex;gap:4px;">
          <span class="chip active" style="padding:3px 10px;font-size:11.5px">全部 128</span>
          <span class="chip" style="padding:3px 10px;font-size:11.5px">已固定 4</span>
          <span class="chip" style="padding:3px 10px;font-size:11.5px">文本</span>
          <span class="chip" style="padding:3px 10px;font-size:11.5px">图片</span>
          <span class="chip" style="padding:3px 10px;font-size:11.5px">文件/链接</span>
        </div>
        <div style="display:flex;flex-direction:column;gap:8px;flex:1;">
          <div class="card-solid card-selected" style="border-radius:12px;padding:10px 12px;display:flex;justify-content:space-between;gap:10px;">
            <div style="flex:1;min-width:0;">
              <div style="display:flex;align-items:center;gap:6px;margin-bottom:4px;">
                <span class="badge badge-jade">{sf("photo",11)}图像 · 多表示自动回退 TIFF</span>
                <span style="font-size:11px;color:var(--text-secondary)">刚刚 · Figma</span>
              </div>
              <div style="font-size:13px;font-weight:600">青瓷釉面_组件视觉规范稿 (1440 × 900 px)</div>
              <div style="font-size:11px;color:var(--text-secondary)">跳过前序 0 字节空 PNG，成功回退提取 1.8 MB 无损图像</div>
            </div>
            <img src="{img_card}" style="width:68px;height:52px;border-radius:8px;object-fit:cover;border:1px solid var(--border-soft)" />
          </div>

          <div class="card-solid" style="border-radius:12px;padding:10px 12px;">
            <div style="display:flex;justify-content:space-between;margin-bottom:4px;">
              <span class="badge badge-info">{sf("code",11)}代码 · 已固定</span>
              <span style="font-size:11px;color:var(--text-secondary)">{sf("pinFill",11,"color:var(--jade-deep)")} 4 分钟前 · Xcode</span>
            </div>
            <div class="mono" style="font-size:11.5px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">let gap = CGRect(x: left.maxX, y: safeBandBottom, width: right.minX - left.maxX, height: safeAreaTop)</div>
          </div>

          <div class="card-solid" style="border-radius:12px;padding:10px 12px;">
            <div style="display:flex;justify-content:space-between;margin-bottom:4px;">
              <span class="badge badge-jade">{sf("doc",11)}富文本 RTF 原始字节</span>
              <span style="font-size:11px;color:var(--text-secondary)">9 分钟前 · 备忘录</span>
            </div>
            <div style="font-size:12.5px">以织为枢 · 事随心成 —— 温润青玉与原生液态玻璃分层设计原则纪要</div>
          </div>

          <div class="card-solid" style="border-radius:12px;padding:10px 12px;">
            <div style="display:flex;justify-content:space-between;margin-bottom:4px;">
              <span class="badge badge-jade">{sf("folder",11)}本地文件引用</span>
              <span style="font-size:11px;color:var(--text-secondary)">18 分钟前 · Finder</span>
            </div>
            <div style="font-size:12.5px;font-weight:600">WeavePivotFeatureIcons.xcassets (38 项矢量文件)</div>
          </div>
        </div>
        <div style="padding:8px 10px;border-radius:12px;background:var(--surface-card);border:1px solid var(--border-soft);display:flex;justify-content:space-between;align-items:center;font-size:11.5px;color:var(--text-secondary);">
          <span><span class="kbd">Return</span> 写回剪贴板</span>
          <span><span class="kbd">⌘D</span> 收入织台</span>
          <span><span class="kbd">⌘P</span> 固定</span>
          <span><span class="kbd">Space</span> 详情预览</span>
        </div>
      </div>

      <!-- Right: Hub Clipboard Inspector Split View -->
      <div style="height:756px;min-width:0;border-radius:22px;background:var(--win-shell-bg);box-shadow:var(--win-shadow);display:flex;overflow:hidden;">
        {sidebar_html(active="clipboard", v02=False)}
        <div style="flex:1;min-width:0;padding:16px 18px;background:var(--surface-canvas);display:flex;flex-direction:column;gap:12px;">
          <div style="display:flex;justify-content:space-between;align-items:center;">
            <div><div style="font-size:20px;font-weight:600">剪贴板中枢 · 实时详情检视</div><div style="font-size:12px;color:var(--text-secondary)">重复复制自动 SHA-256 指纹去重置顶 · 来源无法确认时诚实标注未知</div></div>
            <span class="btn-secondary">{sf("pause",12)}暂停记录…</span>
          </div>
          <div class="card-solid" style="flex:1;padding:16px;display:flex;flex-direction:column;justify-content:space-between;">
            <div>
              <img src="{img_card}" style="width:100%;height:280px;object-fit:cover;border-radius:12px;border:1px solid var(--border-soft)" />
              <div style="margin-top:14px;font-size:16px;font-weight:600">青瓷釉面_组件视觉规范稿.tiff</div>
              <div style="display:grid;grid-template-columns:repeat(2,1fr);gap:8px;margin-top:12px;padding:12px;border-radius:12px;background:var(--surface-elevated);font-size:12px;">
                <div><span style="color:var(--text-secondary)">UTType 类型：</span><span class="mono">public.tiff</span></div>
                <div><span style="color:var(--text-secondary)">像素尺寸：</span><span>1440 × 900 px (@2x)</span></div>
                <div><span style="color:var(--text-secondary)">受管缓存体积：</span><span>1.82 MB (上限 10 MB)</span></div>
                <div><span style="color:var(--text-secondary)">启发式来源：</span><span>Figma (非绝对归因)</span></div>
              </div>
            </div>
            <div style="display:flex;justify-content:space-between;align-items:center;padding-top:12px;border-top:1px solid var(--border-soft);">
              <span class="btn-danger" style="padding:5px 12px">{sf("trash",13)}删除此条</span>
              <div style="display:flex;gap:8px;">
                <span class="btn-secondary">{wp("quick-collect",15)}一键收入织台</span>
                <span class="btn-jade">{sf("copy",13)}写回系统剪贴板</span>
              </div>
            </div>
          </div>
        </div>
      </div>
    </div>'''


def _clipboard_dark_privacy_body() -> str:
    return f'''
    <div style="width:100%;height:100%;padding:16px;background:var(--surface-canvas);display:grid;grid-template-columns:1fr 1fr;gap:16px;">
      <!-- Left: Paused State + Sensitive Skipped + Empty Search -->
      <div class="card-solid" style="padding:18px;display:flex;flex-direction:column;gap:14px;">
        <div style="padding:12px 14px;border-radius:14px;background:var(--state-warning-bg);border:1px solid rgba(255,214,10,0.42);display:flex;align-items:center;justify-content:space-between;">
          <div style="display:flex;align-items:center;gap:10px;">
            <span style="color:var(--state-warning)">{sf("pause",16)}</span>
            <div>
              <div style="font-size:13.5px;font-weight:600;color:var(--state-warning)">剪贴板记录已暂停（剩余 12:45 自动恢复）</div>
              <div style="font-size:11.5px;color:var(--text-secondary)">暂停期间零正文读取；恢复时自动重置 changeCount 基准，绝不回溯补采密码。</div>
            </div>
          </div>
          <span class="btn-jade" style="flex-shrink:0">立即恢复</span>
        </div>

        <div style="padding:10px 14px;border-radius:12px;background:var(--surface-elevated);border:1px solid var(--border-soft);display:flex;align-items:center;justify-content:space-between;font-size:12px;">
          <span style="display:flex;align-items:center;gap:8px">{sf("shield",15,"color:var(--jade-primary)")}已自动拦截跳过 3 次带 Concealed / Transient 敏感密码标记的复制动作</span>
          <span class="badge badge-jade">ADR-013 保护生效</span>
        </div>

        <div style="display:flex;align-items:center;gap:8px;padding:8px 12px;border-radius:12px;background:var(--surface-elevated);border:1px solid var(--jade-border);">
          {sf("search",14)}<span style="flex:1;font-weight:500">SECRET_PRODUCTION_KEY</span><span style="color:var(--text-secondary)">{sf("close",12)}</span>
        </div>

        <div style="flex:1;border-radius:14px;border:1px dashed var(--border-strong);display:flex;flex-direction:column;align-items:center;justify-content:center;text-align:center;padding:24px;">
          <div style="width:46px;height:46px;border-radius:50%;background:var(--surface-elevated);display:flex;align-items:center;justify-content:center;color:var(--text-secondary);margin-bottom:12px;">{sf("search",20)}</div>
          <div style="font-size:16px;font-weight:600">未找到匹配「SECRET_PRODUCTION_KEY」的记录</div>
          <div style="font-size:12.5px;color:var(--text-secondary);max-width:420px;margin-top:6px;">来自排除应用（如 1Password、钥匙串访问）或含敏感标记的内容不会被织枢采集落盘。</div>
          <span class="btn-secondary" style="margin-top:14px">清除搜索词 (Esc)</span>
        </div>
      </div>

      <!-- Right: Native ConfirmSheet for Clear All -->
      <div class="card-solid" style="position:relative;padding:24px;display:flex;flex-direction:column;justify-content:center;align-items:center;background:radial-gradient(circle at top, rgba(90,196,165,0.10), var(--surface-card));">
        <span class="badge badge-jade" style="position:absolute;top:16px;right:16px">TC-CLIP-04 · 原子清理确认弹窗</span>
        <div class="lg-surface" style="width:470px;border-radius:22px;padding:24px;display:flex;flex-direction:column;gap:14px;">
          <div style="display:flex;align-items:center;gap:12px;">
            <div style="width:44px;height:44px;border-radius:12px;background:var(--state-error-bg);color:var(--state-error);display:flex;align-items:center;justify-content:center">{sf("trash",22)}</div>
            <div>
              <div style="font-size:17px;font-weight:600">确认清空全部剪贴板历史？</div>
              <div style="font-size:12px;color:var(--text-secondary)">此操作将在单一事务内彻底清除本地索引与缓存且不可恢复</div>
            </div>
          </div>
          <div style="padding:12px 14px;border-radius:12px;background:var(--surface-card);border:1px solid var(--border-soft);font-size:12.5px;display:flex;flex-direction:column;gap:6px;">
            <div>• 即将清除：<b>312 条</b>未转入织台的剪贴板记录及 <b>46.5 MB</b> 受管 UUID 缓存</div>
            <div style="color:var(--jade-deep)">• <b>安全保留承诺</b>：已收入「织台」的常驻素材，以及磁盘上的<b>所有外部用户原始文件</b>将 100% 完好保留，绝不误删。</div>
          </div>
          <label style="display:flex;align-items:center;gap:8px;font-size:12.5px;color:var(--text-secondary);">
            <span style="width:16px;height:16px;border-radius:4px;border:1.5px solid var(--border-strong);display:inline-block"></span>
            同时移除已「固定（Pin）」的 4 条常用剪贴片段
          </label>
          <div style="display:flex;justify-content:flex-end;gap:10px;margin-top:6px;">
            <span class="btn-secondary" style="padding:7px 16px">取消 (Esc)</span>
            <span class="btn-danger" style="padding:7px 18px;background:var(--state-error);color:#FFF">确认清空剪贴板历史</span>
          </div>
        </div>
      </div>
    </div>'''


def generate_clipboard_screens() -> list[tuple[Path, int, int, str, str]]:
    out_dir = DESIGN_DIR / "prototypes" / "clipboard"
    out_dir.mkdir(parents=True, exist_ok=True)
    jobs = []
    h1 = page_shell(
        "剪贴板轻量快取面板（⇧⌘V）与主窗口详情检视联动原型",
        "PROTO-CLIP-01", "CLIP-01, CLIP-03, ADR-013", "1440 × 840 pt (@2x 2880×1680 px)",
        "light", _clipboard_light_body(), 1440, 840
    )
    p1 = out_dir / "source-clipboard-quickpanel-and-hub.html"
    p1.write_text(h1, encoding="utf-8")
    jobs.append((p1, 1440, 840, str(out_dir / "prototype-clipboard-quickpanel-and-hub-light-v2@2x.png"), "PROTO-CLIP-01"))

    h2 = page_shell(
        "剪贴板隐私保护态：暂停记录横幅、敏感跳过、搜索无结果与原子清空确认（深色）",
        "PROTO-CLIP-01", "CLIP-02, DATA-01, ADR-009/013", "1440 × 820 pt (@2x 2880×1640 px)",
        "dark", _clipboard_dark_privacy_body(), 1440, 820
    )
    p2 = out_dir / "source-clipboard-privacy-and-dark.html"
    p2.write_text(h2, encoding="utf-8")
    jobs.append((p2, 1440, 820, str(out_dir / "prototype-clipboard-privacy-and-dark-v2@2x.png"), "PROTO-CLIP-01"))
    return jobs
