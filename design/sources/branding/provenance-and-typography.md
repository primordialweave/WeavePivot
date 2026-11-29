# 品牌图形与字标字体溯源（Brand V3）

| 内容 | 版本与来源说明 |
| --- | --- |
| 品牌字标规范 | [Primordial Weave Typography](https://github.com/primordialweave/brand/blob/main/guidelines/typography.md)，与 [Typography Tokens](https://github.com/primordialweave/brand/blob/main/design-tokens/typography.json) 一致。 |
| 英文字标 | EB Garamond Bold（Version 1.002，上游 [EBGaramond12](https://github.com/octaviopardo/EBGaramond12/blob/master/fonts/ttf/EBGaramond-Bold.ttf)）；本仓库仅交付已转曲的矢量路径 `brand-weavepivot-wordmark-en.svg` 与 PNG，不包含任何字体二进制。 |
| 中文字标 | Noto Serif CJK SC（思源宋体体系，Version 2.003，上游 [Noto CJK](https://github.com/notofonts/noto-cjk)）；仅交付转曲路径 `brand-weavepivot-wordmark-zh.svg` 与 PNG。 |
| 字体许可 | 上游元数据均为 SIL OFL 1.1；项目安装包内零 `.ttf`/`.otf`/`.ttc`/WebFont 文件。 |
| **Brand V3 主标志与 AppIcon（2026-11-29 定稿）** | 四方宋瓷青玉如意云纹交织结 + 中心拉丝暖香槟金（`#DFBE7A`）旋转菱枢，保留 9 处干净负形孔洞。默认主图标为 **浅瓷青玉（`brand-weavepivot-app-icon-light.png` / `AppIcon.appiconset`）**，另附 **曜黑青玉（`brand-weavepivot-app-icon-dark.png`）** 备选；透明独立主标 `brand-weavepivot-mark-primary.png` 经 400% 微距验证零边缘黑杂点。 |
| **Brand V3 单色标与菜单栏模板** | `brand-weavepivot-mark-mono-{black,jade,white}.svg` 与 `icon-weavepivot-menu-bar-template.svg`（`20×18 pt`）均采用纯闭合 `fill-rule="evenodd"` 矢量路径，完全无 `<mask>` 遮罩，确保 macOS AppKit `isTemplate = true` 与 Retina `1x/2x/3x` 像素级锐利。 |
| 织枢朱砂印 | 本项目独立图形（`source-vermilion-seal.png` / `brand-weavepivot-seal-vermilion.svg`），未复用组织「織」印章。 |
| 专属功能图标与东方纹样 | 8 枚 `24×24` 模板矢量 SVG（`design/assets/icons/feature/`）与 8 款东方纹样（`design/assets/patterns/eastern/`）；常规控件按项目规范使用系统 SF Symbols（30 项映射）及 122 枚代码驱动动态玉器图标。 |

品牌项目资产的发布和复用权利遵循权利人决定，不能由文件所在代码仓库的代码许可推定。
