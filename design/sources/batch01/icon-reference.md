# 图标使用对照

`assets/icons/feature/` 中的 SVG 为自绘矢量母版。依照接入说明将 `.imageset` 导入 Xcode。系统名称是原生 API 参数，不是包内文件；fallback 也要经过系统查询。

## 8 个织枢专属图标

| 功能 | 资产名 | 备用系统名称 | 使用位置 |
| --- | --- | --- | --- |
| 织岛 | `wp-icon-island-hub` | `rectangle` | 织岛入口与导航标识 |
| 织台 | `wp-icon-weave-desk` | `rectangle.split.2x1` | 织台工作区入口 |
| 织流 | `wp-icon-weave-flow` | `arrow.triangle.branch` | 织流工作流入口 |
| 收入织台 | `wp-icon-quick-collect` | `tray.and.arrow.down` | 将当前选中内容收入织台 |
| 截图入台 | `wp-icon-capture-to-desk` | `viewfinder` | 截图后直接送入织台 |
| 剪贴送入织流 | `wp-icon-clipboard-to-flow` | `doc.on.clipboard` | 从选中的剪贴板条目发送到织流 |
| 织流预设 | `wp-icon-flow-presets` | `list.bullet.rectangle` | 已有织流预设与模板 |
| 织流结果 | `wp-icon-flow-results` | `checkmark.circle` | 查看已完成的织流产出 |

## 30 个系统图标

| 模块 | 语义 ID | 动作 | 首选符号 | 备用符号 |
| --- | --- | --- | --- | --- |
| 剪贴板 | `clipboard-history` | 历史 | `clock.arrow.circlepath` | `clock` |
| 剪贴板 | `clipboard-copy` | 复制 | `doc.on.doc` | `doc` |
| 剪贴板 | `clipboard-paste` | 粘贴 | `doc.on.clipboard` | `doc` |
| 剪贴板 | `clipboard-search` | 搜索 | `magnifyingglass` | `list.bullet` |
| 剪贴板 | `clipboard-pin` | 固定条目 | `pin` | `star` |
| 剪贴板 | `clipboard-clear` | 删除或清空 | `trash` | `minus.circle` |
| 截图 | `capture-start` | 开始截图 | `camera` | `photo` |
| 截图 | `capture-region` | 选取区域 | `viewfinder` | `crop` |
| 截图 | `capture-window` | 截取窗口 | `macwindow` | `rectangle` |
| 截图 | `capture-preview` | 预览截图 | `eye` | `photo` |
| 截图 | `capture-annotate` | 标注 | `pencil.tip` | `pencil` |
| 截图 | `capture-extract-text` | 提取图中文字 | `text.viewfinder` | `text.alignleft` |
| 压缩归档 | `archive-browse` | 归档浏览 | `archivebox` | `folder` |
| 压缩归档 | `archive-compress` | 生成压缩包 | `doc.zipper` | `archivebox` |
| 压缩归档 | `archive-extract` | 解压到目录 | `arrow.down.to.line` | `arrow.down` |
| 压缩归档 | `archive-destination` | 选择目标目录 | `folder` | `doc` |
| 压缩归档 | `archive-encrypted` | 加密归档 | `lock` | `exclamationmark.circle` |
| 文件 | `file-open` | 文件 | `doc` | `doc` |
| 文件 | `file-folder` | 文件夹 | `folder` | `doc` |
| 文件 | `file-import` | 导入至当前模块 | `square.and.arrow.down` | `arrow.down` |
| 文件 | `file-export` | 导出 | `square.and.arrow.up` | `arrow.up` |
| 文件 | `file-reveal` | 在 Finder 中显示 | `arrow.up.right.square` | `folder` |
| 文件 | `file-link` | 链接 | `link` | `doc` |
| 工作流 | `flow-start` | 开始执行 | `play.fill` | `play` |
| 工作流 | `flow-pause` | 暂停 | `pause.fill` | `pause` |
| 工作流 | `flow-stop` | 停止 | `stop.fill` | `stop` |
| 工作流 | `flow-repeat` | 重新执行 | `arrow.clockwise` | `arrow.right` |
| 工作流 | `flow-add-step` | 新增步骤 | `plus.circle` | `plus` |
| 工作流 | `flow-success` | 执行成功 | `checkmark.circle` | `checkmark` |
| 工作流 | `flow-failure` | 失败或需处理 | `exclamationmark.triangle` | `exclamationmark.circle` |
