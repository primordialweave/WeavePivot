from pathlib import Path
from common_ui import DESIGN_DIR, asset_url, page_shell, sf


def _settings_light_body() -> str:
    return f'''
    <div style="width:100%;height:100%;padding:16px;background:var(--surface-canvas);display:grid;grid-template-columns:1fr 1fr;gap:16px;">
      <!-- Left: Privacy & Retention Settings (ADR-009 / ADR-013) -->
      <div class="card-solid" style="padding:20px;display:flex;flex-direction:column;gap:14px;">
        <div style="display:flex;justify-content:space-between;align-items:center;border-bottom:1px solid var(--border-soft);padding-bottom:12px;">
          <div style="display:flex;align-items:center;gap:10px;">
            <div class="traffic-lights"><span class="tl red"></span><span class="tl yellow"></span><span class="tl green"></span></div>
            <span style="font-size:16px;font-weight:600;margin-left:8px">偏好设置 · 隐私与本地存储（ADR-009 定稿）</span>
          </div>
          <span class="badge badge-jade">CLIP-02 / DATA-01</span>
        </div>

        <div style="padding:12px 14px;border-radius:14px;background:var(--surface-elevated);display:flex;align-items:center;justify-content:space-between;">
          <div>
            <div style="font-weight:600;font-size:13.5px">仅内存无痕模式（Session Memory-Only）</div>
            <div style="font-size:11.5px;color:var(--text-secondary)">开启后剪贴板历史完全驻留内存、零磁盘写入，退出织枢即彻底销毁</div>
          </div>
          <div style="width:40px;height:22px;border-radius:999px;background:#CBD5D2;padding:2px;display:flex;align-items:center;"><span style="width:18px;height:18px;border-radius:50%;background:#FFF"></span></div>
        </div>

        <div style="display:grid;grid-template-columns:1fr 1fr;gap:10px;">
          <div style="padding:12px;border-radius:12px;border:1px solid var(--border-soft);">
            <div style="font-size:12px;color:var(--text-secondary)">剪贴板默认保留时长</div>
            <div style="font-size:15px;font-weight:600;margin-top:4px;display:flex;justify-content:space-between;"><span>最近 30 天（默认）</span><span>▾</span></div>
          </div>
          <div style="padding:12px;border-radius:12px;border:1px solid var(--border-soft);">
            <div style="font-size:12px;color:var(--text-secondary)">保留条数与单条载荷上限</div>
            <div style="font-size:15px;font-weight:600;margin-top:4px;">500 条 · 单条 ≤ 10 MB</div>
          </div>
        </div>

        <div style="padding:12px 14px;border-radius:12px;border:1px solid var(--border-soft);display:flex;flex-direction:column;gap:8px;">
          <div style="display:flex;justify-content:space-between;align-items:center;">
            <span style="font-weight:600;font-size:13px">敏感内容拦截与启发式排除应用</span>
            <span class="badge badge-ok">自动跳过 Concealed/Transient 已启用</span>
          </div>
          <div style="display:flex;gap:8px;flex-wrap:wrap;">
            <span class="btn-secondary" style="font-size:11.5px;padding:3px 10px">{sf("lock",11)}1Password ✕</span>
            <span class="btn-secondary" style="font-size:11.5px;padding:3px 10px">{sf("lock",11)}钥匙串访问 ✕</span>
            <span class="btn-secondary" style="font-size:11.5px;padding:3px 10px">{sf("code",11)}终端 (Terminal) ✕</span>
            <span class="btn-secondary" style="font-size:11.5px;padding:3px 10px;color:var(--jade-deep)">+ 添加应用…</span>
          </div>
          <div style="font-size:11px;color:var(--text-secondary)">注：macOS 公开 API 下应用归属为启发式判定；复制高密凭据时建议同步使用菜单栏「暂停记录」。</div>
        </div>

        <div style="margin-top:auto;padding:12px 14px;border-radius:14px;background:var(--surface-elevated);display:flex;flex-direction:column;gap:8px;">
          <div style="display:flex;justify-content:space-between;font-size:12.5px;">
            <span><b>受管缓存占用：48.6 MB</b> / 软上限 512 MB</span>
            <span style="color:var(--jade-deep)">外部引用文件拷贝：0 B</span>
          </div>
          <div style="height:8px;border-radius:999px;background:rgba(120,145,140,0.18);overflow:hidden;"><div style="width:12%;height:100%;background:var(--jade-primary);border-radius:999px"></div></div>
          <div style="display:flex;justify-content:space-between;align-items:center;margin-top:2px;">
            <span style="font-size:11px;color:var(--text-secondary)">~/Library/Application Support/WeavePivot/</span>
            <span class="btn-danger" style="padding:4px 12px;font-size:12px">{sf("trash",12)}一键清空剪贴板历史…</span>
          </div>
        </div>
      </div>

      <!-- Right: Global Shortcuts & Conflict Detection + Island Placement -->
      <div class="card-solid" style="padding:20px;display:flex;flex-direction:column;gap:14px;">
        <div style="display:flex;justify-content:space-between;align-items:center;border-bottom:1px solid var(--border-soft);padding-bottom:12px;">
          <span style="font-size:16px;font-weight:600">偏好设置 · 全局快捷键与织岛定位（CORE-02）</span>
          <span class="badge badge-jade">TC-CORE-02</span>
        </div>

        <div style="display:flex;flex-direction:column;gap:8px;">
          <div style="display:flex;justify-content:space-between;align-items:center;padding:10px 14px;border-radius:12px;background:var(--surface-elevated);">
            <div><div style="font-weight:600;font-size:13px">唤起 / 收起织岛面板</div><div style="font-size:11px;color:var(--text-secondary)">随时在当前屏幕顶部展开轻量液态玻璃胶囊</div></div>
            <span class="kbd" style="font-size:13px;padding:4px 12px;background:var(--surface-card)">⌥ Space</span>
          </div>
          <div style="display:flex;justify-content:space-between;align-items:center;padding:10px 14px;border-radius:12px;background:var(--surface-elevated);">
            <div><div style="font-weight:600;font-size:13px">快速呼出剪贴板悬浮窗</div><div style="font-size:11px;color:var(--text-secondary)">默认聚焦搜索框，回车直接写回系统剪贴板</div></div>
            <span class="kbd" style="font-size:13px;padding:4px 12px;background:var(--surface-card)">⇧ ⌘ V</span>
          </div>
          <div style="display:flex;justify-content:space-between;align-items:center;padding:10px 14px;border-radius:12px;background:var(--surface-elevated);">
            <div><div style="font-weight:600;font-size:13px">触发区域截图</div><div style="font-size:11px;color:var(--text-secondary)">默认设为 ⇧⌘6，避开系统截屏面板</div></div>
            <span class="kbd" style="font-size:13px;padding:4px 12px;background:var(--surface-card);border-color:var(--jade-hover);color:var(--jade-deep)">⇧ ⌘ 6</span>
          </div>
          <!-- Conflict Detection Inline Demo -->
          <div style="padding:10px 14px;border-radius:12px;background:var(--state-warning-bg);border:1px solid rgba(217,138,0,0.38);display:flex;align-items:center;justify-content:space-between;gap:10px;">
            <div style="display:flex;align-items:center;gap:8px;font-size:12px;">
              <span style="color:var(--state-warning)">{sf("warning",15)}</span>
              <span><b>冲突检测示例</b>：您刚尝试录入的 <span class="kbd">⇧⌘5</span> 已被 macOS 系统「截屏与录制选项」占用，已为您保留 <span class="kbd">⇧⌘6</span>。</span>
            </div>
            <span class="btn-secondary" style="font-size:11px;padding:3px 9px;flex-shrink:0">重新录入</span>
          </div>
        </div>

        <div style="margin-top:auto;padding:14px;border-radius:14px;border:1px solid var(--border-soft);display:flex;flex-direction:column;gap:10px;">
          <div style="font-weight:600;font-size:13.5px">织岛多显示器定位策略</div>
          <div style="display:grid;grid-template-columns:repeat(3,1fr);gap:8px;font-size:12px;">
            <div style="padding:8px 10px;border-radius:10px;background:var(--jade-soft-bg);border:1px solid var(--jade-border);font-weight:600;color:var(--jade-ink);text-align:center">跟随鼠标所在屏 ✓</div>
            <div style="padding:8px 10px;border-radius:10px;background:var(--surface-elevated);text-align:center;color:var(--text-secondary)">跟随活跃窗口屏</div>
            <div style="padding:8px 10px;border-radius:10px;background:var(--surface-elevated);text-align:center;color:var(--text-secondary)">固定在主显示器</div>
          </div>
          <div style="display:flex;justify-content:space-between;font-size:12px;color:var(--text-secondary);">
            <span>完成微提示驻留时长（motion.completionHold）</span>
            <span class="mono" style="font-weight:600;color:var(--text-primary)">600 ms</span>
          </div>
        </div>
      </div>
    </div>'''


def _settings_dark_about_body() -> str:
    mark = asset_url("assets/branding/brand-weavepivot-mark-primary.png")
    seal = asset_url("assets/branding/brand-weavepivot-seal-vermilion.png")
    banner = asset_url("assets/backgrounds/interface/background-ink-wash-dark-card.png")
    return f'''
    <div style="width:100%;height:100%;padding:16px;background:var(--surface-canvas);display:grid;grid-template-columns:0.96fr 1.04fr;gap:16px;">
      <!-- Left: General, Localization & File Reference Policy -->
      <div class="card-solid" style="padding:22px;display:flex;flex-direction:column;gap:14px;">
        <div style="display:flex;justify-content:space-between;align-items:center;border-bottom:1px solid var(--border-soft);padding-bottom:12px;">
          <span style="font-size:16px;font-weight:600">通用、语言与无障碍设置（深色外观）</span>
          <span class="badge badge-jade">CORE-01 / A11Y-01</span>
        </div>

        <div style="padding:12px 14px;border-radius:12px;background:var(--surface-elevated);display:flex;justify-content:space-between;align-items:center;">
          <div><div style="font-weight:600;font-size:13.5px">界面语言（免重启实时切换）</div><div style="font-size:11.5px;color:var(--text-secondary)">基于原生 Localizable.xcstrings 驱动菜单与全部视图</div></div>
          <div style="display:flex;gap:4px;"><span class="chip" style="font-size:11.5px;padding:3px 9px">跟随系统</span><span class="chip active" style="font-size:11.5px;padding:3px 9px">简体中文</span><span class="chip" style="font-size:11.5px;padding:3px 9px">English</span></div>
        </div>

        <div style="padding:12px 14px;border-radius:12px;background:var(--surface-elevated);display:flex;justify-content:space-between;align-items:center;">
          <div><div style="font-weight:600;font-size:13.5px">外部文件拖入织台默认方式</div><div style="font-size:11.5px;color:var(--text-secondary)">保存 Bookmark 引用不占双倍磁盘空间，移除记录绝不删原文件</div></div>
          <span class="badge badge-jade">建立安全引用（推荐）▾</span>
        </div>

        <div style="padding:12px 14px;border-radius:12px;background:var(--surface-elevated);display:flex;justify-content:space-between;align-items:center;">
          <div><div style="font-weight:600;font-size:13.5px">视觉与动效辅助功能</div><div style="font-size:11.5px;color:var(--text-secondary)">自动同步系统「降低透明度」与「减少动态效果」设置</div></div>
          <span class="badge badge-ok">已联动 macOS 辅助功能</span>
        </div>

        <div style="margin-top:auto;padding:14px;border-radius:14px;border:1px solid var(--border-soft);display:flex;flex-direction:column;gap:8px;">
          <div style="font-weight:600;font-size:13px">系统权限实时诊断面板</div>
          <div style="display:flex;justify-content:space-between;font-size:12.5px;"><span>屏幕录制（区域截图按需使用）</span><span class="badge badge-ok">已授权</span></div>
          <div style="display:flex;justify-content:space-between;font-size:12.5px;"><span>联网与云端遥测权限</span><span class="badge badge-jade">未请求（100% 本地离线）</span></div>
        </div>
      </div>

      <!-- Right: Brand V2 About Card (3D Jade Mark + Seal + Provenance) -->
      <div class="card-solid" style="position:relative;overflow:hidden;background:url('{banner}') center/cover;padding:28px;display:flex;flex-direction:column;justify-content:space-between;">
        <div style="display:flex;justify-content:space-between;align-items:center;">
          <span class="badge badge-jade">关于织枢 · 品牌资产 V2 正式呈现</span>
          <span class="badge badge-jade">ADR-008 Developer ID 公证版</span>
        </div>

        <div style="display:flex;flex-direction:column;align-items:center;text-align:center;margin:auto 0;">
          <img src="{mark}" style="width:156px;height:78px;object-fit:contain;filter:drop-shadow(0 10px 24px rgba(0,0,0,0.45))" />
          <div style="display:flex;align-items:center;gap:10px;margin-top:16px;">
            <span style="font-size:30px;font-weight:700;letter-spacing:2px;color:#EDF6F0">织枢</span>
            <span style="font-size:26px;font-weight:600;color:#D4EFE6;font-family:Georgia,serif">WeavePivot</span>
            <img src="{seal}" style="width:20px;height:32px;object-fit:contain" />
          </div>
          <div style="font-size:13.5px;color:#A8EBD8;margin-top:6px;letter-spacing:3px">以织为枢 · 事随心成</div>
          <div style="margin-top:14px;display:flex;gap:8px;">
            <span class="badge badge-jade mono">Version 0.1.0 (macOS 26.0+)</span>
            <span class="badge badge-jade">Primordial Weave · 原初织界</span>
          </div>
        </div>

        <div style="padding:12px 16px;border-radius:14px;background:rgba(15,24,22,0.74);-webkit-backdrop-filter:blur(14px);border:1px solid var(--border-soft);font-size:11.5px;color:var(--text-secondary);display:flex;justify-content:space-between;align-items:center;">
          <span>零强制账号 · 零默认云上传 · 字标采用 SIL OFL 1.1 转曲路径（未打包第三方字体二进制）</span>
          <span class="btn-secondary" style="font-size:11px;padding:3px 10px">查看开源与隐私声明</span>
        </div>
      </div>
    </div>'''


def generate_settings_screens() -> list[tuple[Path, int, int, str, str]]:
    out_dir = DESIGN_DIR / "prototypes" / "settings"
    out_dir.mkdir(parents=True, exist_ok=True)
    jobs = []
    h1 = page_shell(
        "偏好设置：隐私与存储保留策略（30天/500条/仅内存模式）及全局热键冲突检测",
        "PROTO-SET-01", "CORE-02, CLIP-02, DATA-01, ADR-009", "1440 × 820 pt (@2x 2880×1640 px)",
        "light", _settings_light_body(), 1440, 820
    )
    p1 = out_dir / "source-settings-privacy-and-shortcuts.html"
    p1.write_text(h1, encoding="utf-8")
    jobs.append((p1, 1440, 820, str(out_dir / "prototype-settings-privacy-and-shortcuts-light-v2@2x.png"), "PROTO-SET-01"))

    h2 = page_shell(
        "偏好设置：通用双语、权限诊断与品牌 V2 关于页（深色外观）",
        "PROTO-SET-01", "CORE-01, A11Y-01, ADR-008/010", "1440 × 800 pt (@2x 2880×1600 px)",
        "dark", _settings_dark_about_body(), 1440, 800
    )
    p2 = out_dir / "source-settings-general-and-about.html"
    p2.write_text(h2, encoding="utf-8")
    jobs.append((p2, 1440, 800, str(out_dir / "prototype-settings-general-and-about-dark-v2@2x.png"), "PROTO-SET-01"))
    return jobs
