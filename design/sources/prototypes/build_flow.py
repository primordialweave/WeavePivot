from pathlib import Path
from common_ui import DESIGN_DIR, asset_url, page_shell, sf, sidebar_html, wp


def _flow_v02_body() -> str:
    bg = asset_url("assets/backgrounds/interface/background-celadon-light-wide.png")
    return f'''
    <div style="width:100%;height:100%;background:url('{bg}') center/cover;padding:16px;display:flex;align-items:center;justify-content:center;">
      <div style="width:1280px;height:768px;border-radius:22px;background:var(--win-shell-bg);box-shadow:var(--win-shadow);display:flex;overflow:hidden;">
        {sidebar_html(active="flow", v02=True)}
        <div style="flex:1;padding:16px 20px;background:var(--surface-canvas);display:grid;grid-template-columns:1.12fr 0.88fr;gap:16px;">
          <!-- Left: V0.2 Flow Presets (FLOW-01) -->
          <div style="display:flex;flex-direction:column;gap:12px;">
            <div style="display:flex;justify-content:space-between;align-items:center;">
              <div>
                <div style="font-size:21px;font-weight:600">织流预设中心 <span class="badge badge-jade" style="vertical-align:middle;margin-left:6px">V0.2 正式解锁</span></div>
                <div style="font-size:12px;color:var(--text-secondary)">将多步高频动作串联为一键连续流，基于内部 TaskEngine 协作式异步执行</div>
              </div>
              <span class="btn-jade">{sf("play",12)}立即运行预设</span>
            </div>

            <div class="card-solid card-selected" style="padding:16px;display:flex;flex-direction:column;gap:12px;">
              <div style="display:flex;justify-content:space-between;align-items:center;">
                <span style="font-weight:600;font-size:15px">{wp("flow-presets",17,"color:var(--jade-deep);vertical-align:-3px")} 预设 1：区域截图提取文字并智能清洗</span>
                <span class="badge badge-ok">上次耗时 0.42s</span>
              </div>
              <div style="display:grid;grid-template-columns:repeat(4,1fr);gap:8px;">
                <div style="padding:10px;border-radius:12px;background:var(--surface-elevated);text-align:center;"><div style="color:var(--jade-deep)">{sf("region",18)}</div><div style="font-size:12px;font-weight:600;margin-top:4px">1. 区域截图</div><div style="font-size:10.5px;color:var(--text-secondary)">⇧⌘6 框选</div></div>
                <div style="padding:10px;border-radius:12px;background:var(--surface-elevated);text-align:center;"><div style="color:var(--jade-deep)">{sf("ocr",18)}</div><div style="font-size:12px;font-weight:600;margin-top:4px">2. Vision OCR</div><div style="font-size:10.5px;color:var(--text-secondary)">离线中英识别</div></div>
                <div style="padding:10px;border-radius:12px;background:var(--surface-elevated);text-align:center;"><div style="color:var(--jade-deep)">{sf("doc",18)}</div><div style="font-size:12px;font-weight:600;margin-top:4px">3. 清洗断行</div><div style="font-size:10.5px;color:var(--text-secondary)">合并多余换行</div></div>
                <div style="padding:10px;border-radius:12px;background:var(--jade-soft-bg);border:1px solid var(--jade-border);text-align:center;"><div style="color:var(--jade-deep)">{wp("flow-results",18)}</div><div style="font-size:12px;font-weight:600;margin-top:4px">4. 写回剪贴板</div><div style="font-size:10.5px;color:var(--jade-deep)">并留存记录</div></div>
              </div>
              <div style="padding:10px 12px;border-radius:10px;background:var(--surface-elevated);font-size:12px;display:flex;justify-content:space-between;align-items:center;gap:8px;">
                <span><b>最近产出预览</b>：「以织为枢，将分散的剪贴板、截图与暂存连接成连续体验。」</span>
                <span class="btn-secondary" style="font-size:11px;padding:3px 9px">{sf("copy",11)}复制</span>
              </div>
            </div>

            <div class="card-solid" style="padding:14px 16px;display:flex;flex-direction:column;gap:8px;">
              <div style="display:flex;justify-content:space-between;align-items:center;">
                <span style="font-weight:600;font-size:13.5px">{wp("weave-flow",16,"color:var(--jade-deep);vertical-align:-3px")} 正在执行的异步预设队列（内部 TaskEngine · 不阻塞主线程）</span>
                <span class="badge badge-jade">正交后台 · Esc 收起面板不中断</span>
              </div>
              <div style="height:8px;border-radius:999px;background:var(--surface-elevated);overflow:hidden;"><div style="width:74%;height:100%;background:linear-gradient(90deg,#67D0B1,#4FB08E)"></div></div>
              <div style="display:flex;justify-content:space-between;font-size:11.5px;color:var(--text-secondary);">
                <span>当前步骤：批量转换第 3 / 4 张图像（Display P3 → WebP）</span>
                <span>74% · 支持协作式取消</span>
              </div>
            </div>

            <div style="display:grid;grid-template-columns:1fr 1fr;gap:10px;margin-top:auto;">
              <div class="card-solid" style="padding:14px;">
                <div style="font-weight:600;font-size:13.5px">{sf("photo",14,"color:var(--jade-deep)")} 预设 2：图片批量转 WebP / PNG</div>
                <div style="font-size:11.5px;color:var(--text-secondary);margin-top:4px">选中多张织台图片一键转换格式与限制长边尺寸，绝不覆盖源文件</div>
              </div>
              <div class="card-solid" style="padding:14px;">
                <div style="font-weight:600;font-size:13.5px">{sf("zip",14,"color:var(--jade-deep)")} 预设 3：选中素材一键归档打包</div>
                <div style="font-size:11.5px;color:var(--text-secondary);margin-top:4px">将当前选中的文本、截图与文件安全汇总打包为标准 .zip 交付包</div>
              </div>
            </div>
          </div>

          <!-- Right: V0.2 Safe ZIP Archive Preview & Image Converter (ARCH-01) -->
          <div class="card-solid" style="padding:16px;display:flex;flex-direction:column;justify-content:space-between;">
            <div>
              <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:10px;">
                <span style="font-size:16px;font-weight:600">{sf("archive",16,"color:var(--jade-deep)")} 工具箱 · 安全归档预览与格式转换</span>
                <span class="badge badge-info">PROTO-ARCH-01 · V0.2</span>
              </div>
              <div style="padding:10px 12px;border-radius:12px;background:var(--state-success-bg);font-size:11.5px;color:var(--state-success);font-weight:600;margin-bottom:10px;">
                ✓ 安全预检已通过：无路径穿越 (../)、无外部符号链接劫持、解压膨胀比正常 (42.7 MB → 68.4 MB)
              </div>
              <div style="border:1px solid var(--border-soft);border-radius:12px;padding:10px 12px;display:flex;flex-direction:column;gap:6px;font-size:12.5px;">
                <div style="font-weight:600">{sf("folder",13,"color:var(--jade-deep)")} WeavePivot-Brand-Assets.zip (共 18 项)</div>
                <div style="padding-left:18px;color:var(--text-secondary)">├─ brand-weavepivot-mark-primary.svg (48 KB)</div>
                <div style="padding-left:18px;color:var(--text-secondary)">├─ AppIcon.appiconset/ (10 张标准尺寸 PNG)</div>
                <div style="padding-left:18px;color:var(--text-secondary)">└─ provenance-and-typography.md (4 KB)</div>
              </div>
              <div style="display:flex;justify-content:flex-end;gap:8px;margin-top:10px;">
                <span class="btn-secondary" style="font-size:12px">仅提取选中项至织台</span>
                <span class="btn-jade" style="font-size:12px">{sf("extract",12)}安全解压至选定目录…</span>
              </div>
            </div>

            <div style="border-top:1px solid var(--border-soft);padding-top:14px;">
              <div style="font-weight:600;font-size:14px;margin-bottom:8px">无损源文件图片格式转换器（ImageIO）</div>
              <div style="padding:12px;border-radius:12px;background:var(--surface-elevated);display:flex;justify-content:space-between;align-items:center;font-size:12.5px;">
                <span>输入：<b>4 张 HEIC / TIFF 图像</b> → 目标格式：<b>PNG（保留色彩配置）</b></span>
                <span class="btn-jade" style="font-size:11.5px;padding:4px 12px">开始转换</span>
              </div>
            </div>
          </div>
        </div>
      </div>
    </div>'''


def _flow_v03_dark_body() -> str:
    return f'''
    <div style="width:100%;height:100%;padding:16px;background:var(--surface-canvas);display:grid;grid-template-columns:1.15fr 0.85fr;gap:16px;">
      <!-- Left: V0.3 Serial Workflow Graph Editor -->
      <div class="card-solid" style="padding:20px;display:flex;flex-direction:column;gap:12px;">
        <div style="display:flex;justify-content:space-between;align-items:center;">
          <div>
            <div style="font-size:18px;font-weight:600">V0.3 可配置串行工作流编排器（Weave Flow Studio）</div>
            <div style="font-size:12px;color:var(--text-secondary)">支持自定义步骤顺序、参数校验、单步超时取消与幂等失败重试</div>
          </div>
          <div style="display:flex;gap:8px;"><span class="btn-secondary">{sf("stop",11)}取消运行</span><span class="btn-jade">{sf("play",11)}保存并试运行</span></div>
        </div>

        <div style="display:flex;flex-direction:column;gap:8px;margin-top:4px;">
          <div class="card-solid" style="border-radius:12px;padding:12px 14px;background:var(--surface-elevated);display:flex;justify-content:space-between;align-items:center;">
            <span><b>步骤 1 · 输入源</b>：接收当前选中的织台图片或新截取区域（校验 UTType 属于 public.image）</span>
            <span class="badge badge-ok">已完成 · 2 张图片</span>
          </div>
          <div class="card-solid card-selected" style="border-radius:12px;padding:12px 14px;display:flex;justify-content:space-between;align-items:center;">
            <span><b>步骤 2 · 图像转换与尺寸规整</b>：转换为 WebP（质量 88%），最大宽度限制 1920 px，保留原文件不动</span>
            <span class="badge badge-jade">正在运行 65% · 可取消</span>
          </div>
          <div class="card-solid" style="border-radius:12px;padding:12px 14px;background:var(--surface-elevated);display:flex;justify-content:space-between;align-items:center;">
            <span><b>步骤 3 · 输出归档</b>：按模板 <span class="mono">weave_{{date}}_{{index}}.webp</span> 原子写入目标导出目录并收入织台</span>
            <span class="badge badge-info">排队等待中</span>
          </div>
          <div style="border:1px dashed var(--border-strong);border-radius:12px;padding:9px;text-align:center;font-size:12.5px;color:var(--jade-primary);font-weight:600">+ 插入串行处理步骤（OCR 识别 / 文本清洗 / 重命名 / ZIP 归档）</div>
        </div>
      </div>

      <!-- Right: Parameter Inspector & Execution History -->
      <div class="card-solid" style="padding:20px;display:flex;flex-direction:column;justify-content:space-between;">
        <div>
          <div style="font-size:16px;font-weight:600;margin-bottom:12px">当前选中步骤参数检查器（步骤 2）</div>
          <div style="display:flex;flex-direction:column;gap:10px;font-size:12.5px;">
            <div style="padding:10px 12px;border-radius:10px;background:var(--surface-elevated);display:flex;justify-content:space-between;"><span>输出目标图像格式</span><b>WebP (ImageIO 原生编码) ▾</b></div>
            <div style="padding:10px 12px;border-radius:10px;background:var(--surface-elevated);display:flex;justify-content:space-between;"><span>单步异常中断策略</span><b>立即停止并保留已完成产物 ▾</b></div>
            <div style="padding:10px 12px;border-radius:10px;background:var(--surface-elevated);display:flex;justify-content:space-between;"><span>源文件安全策略</span><b style="color:var(--jade-primary)">只读输入，绝不覆盖原文件</b></div>
          </div>
        </div>

        <div style="border-top:1px solid var(--border-soft);padding-top:14px;">
          <div style="font-size:14px;font-weight:600;margin-bottom:8px">最近执行历史与错误回溯</div>
          <div style="display:flex;flex-direction:column;gap:6px;font-size:12px;">
            <div style="padding:8px 12px;border-radius:10px;background:var(--surface-elevated);display:flex;justify-content:space-between;"><span>14:02 · 截图提取文字清洗</span><span class="badge badge-ok">成功 · 0.39s</span></div>
            <div style="padding:8px 12px;border-radius:10px;background:var(--state-error-bg);display:flex;justify-content:space-between;align-items:center;"><span>13:48 · 批量导出（目标外接盘已断开）</span><span class="btn-secondary" style="font-size:11px;padding:2px 8px">{sf("retry",11)}重试此任务</span></div>
          </div>
        </div>
      </div>
    </div>'''


def generate_flow_screens() -> list[tuple[Path, int, int, str, str]]:
    out_dir = DESIGN_DIR / "prototypes" / "flow"
    out_dir.mkdir(parents=True, exist_ok=True)
    jobs = []
    h1 = page_shell(
        "V0.2 演进蓝图：织流预设中心（FLOW-01）与安全归档解压/图片转换工具箱（ARCH-01）",
        "PROTO-FLOW-01 / ARCH-01", "FLOW-01, ARCH-01 (V0.2 范围)", "1440 × 860 pt (@2x 2880×1720 px)",
        "light", _flow_v02_body(), 1440, 860
    )
    p1 = out_dir / "source-flow-presets-and-toolbox.html"
    p1.write_text(h1, encoding="utf-8")
    jobs.append((p1, 1440, 860, str(out_dir / "prototype-flow-presets-and-toolbox-light-v2@2x.png"), "PROTO-FLOW-01"))

    h2 = page_shell(
        "V0.3 演进蓝图：可配置串行工作流编排器与执行历史回溯（深色外观）",
        "PROTO-FLOW-02", "FLOW-02 (V0.3 范围)", "1440 × 780 pt (@2x 2880×1560 px)",
        "dark", _flow_v03_dark_body(), 1440, 780
    )
    p2 = out_dir / "source-flow-configurable-editor.html"
    p2.write_text(h2, encoding="utf-8")
    jobs.append((p2, 1440, 780, str(out_dir / "prototype-flow-configurable-editor-dark-v2@2x.png"), "PROTO-FLOW-02"))
    return jobs
