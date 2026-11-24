# 织枢 WeavePivot · 品牌素材 V2

本包的根目录为 `design/`，遵循仓库的 [目录结构](https://github.com/primordialweave/WeavePivot/blob/main/docs/engineering/REPOSITORY_STRUCTURE.md) 和 [素材规范](https://github.com/primordialweave/WeavePivot/blob/main/docs/design/ASSET_GUIDELINES.md)。PNG 均为独立素材，未从展板裁切。无需安装字体即可使用交付的 SVG 和 PNG。

| 目录 | 包含内容 |
| --- | --- |
| `assets/branding/` | 透明青玉主 Logo、黑／白／青墨单色 Logo（PNG、SVG）、独立中英字标、朱砂印、横式／分行／全居中／Hero 组合及水墨横幅 |
| `assets/branding/app-icon/` | 主版、浅色、深色、黑色 1024 × 1024 PNG，另附含 10 个槽位的 macOS `AppIcon.appiconset` |
| `assets/icons/menu-bar/` | 连续轮廓的 SVG 模板与 1×／2×／3× PNG，以及默认、激活、更新、暂停彩色状态 |
| `assets/icons/ui-reference/` | 保留上一版的十枚参考图标，实际常用控件仍以系统 SF Symbols 为主 |
| `assets/backgrounds/` · `assets/patterns/` | 山水背景、青玉飘带、远山、春花枝和祥云 |
| `sources/` | 字标转曲、矢量构图、独立的品牌源图、几何核验和预览。品牌 SVG 所引用的同级 PNG 必须一起移动 |
| `assets/manifest.csv` | 文件级索引、源文件、尺寸与 SHA-256，可据此校验交接 |

### 对齐和交叉

- 横式按中英字形的可见下沿找齐，不按文本框对齐。
- 分行款在右侧文字区共享中轴，全居中款的图形和中英字标共享中轴。朱砂印是独立附件，不参与文字宽度计算。
- 单色、深色／黑色 AppIcon 与菜单栏共用同一枚主标志轮廓，保留三个负形开孔。交叉处不做减镂遮罩。
- SVG 字标路径按中文 Noto Serif CJK SC、英文 EB Garamond 排印。详见 `sources/branding/provenance-and-typography.md`。

### 接入

- 默认 App 图标将这里的 `AppIcon.appiconset` 复制至 app 的 `Assets.xcassets` 后接入。深色与黑色是独立备选，不自动注册成系统主题声明。
- 原生菜单栏选 `icon-weavepivot-menu-bar-template`，按 20 × 18 pt 使用，黑色模板由 AppKit 随系统着色。彩色状态图供独立设计与自绘，不能作为系统模板直接代替。
- 本次完成资源尺寸、透明通道、单色连通性及 16／20／24 pt 静态检查。未运行 macOS/Xcode 或修改 GitHub 仓库。
- 项目既有 `prototypes/`、`textures/`、`animations/` 层级留空。本次只修订品牌资产，不把预览当成界面原型。
