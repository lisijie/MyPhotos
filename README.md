# MyPhotos

<p align="center"><img src="docs/icon.png" width="120" alt="MyPhotos icon" /></p>

<p align="center"><b>为群晖 Synology Photos 打造的原生 macOS 客户端</b><br/>
SwiftUI · 界面参考 macOS 照片 App · 直接以共享空间为图库</p>

<p align="center"><img src="docs/screenshots/timeline.png" alt="时间线" /></p>

<p align="center"><img src="docs/screenshots/folder.png" width="900" alt="左侧文件夹树与文件夹照片列表" /></p>

MyPhotos 是一个非官方的群晖 NAS 照片客户端。它直接连接 DSM 上的
Synology Photos Web API，在 Mac 上提供接近系统「照片」App 的浏览、查看与
导出体验，同时内置一个完全离线的演示图库，方便在没有 NAS 时体验界面。

> 本项目与 Synology 官方无关。Synology Photos 的 Web API 未被官方公开承诺，
> DSM 升级后接口可能发生变化。

## 功能

### 连接与账号
- 输入 NAS 地址即可连接：支持 `https://host:5001`、`http://host:5000`、
  反向代理路径，以及 Synology Photos 的 `/photo` 登录门户地址。
- 自动探测 `/webapi` 与 `/photo/webapi` 两种 Photos API 入口。
- 支持 DSM 两步验证（OTP），登录失败时有明确的中文错误提示。
- 可选「信任自签名证书」，只对当前服务器主机生效。
- 密码保存在 macOS 钥匙串；可选自动登录；退出登录会删除保存的密码。
- 「浏览演示图库」无需网络即可打开完整的离线示例。

### 图库浏览（照片来自共享空间）
- **所有照片**：启动即进入共享空间时间线，按年 / 月 / 日分组，滚动加载更多。NAS 未返回真实总数时，顶部不显示数量。
- **文件夹**：左侧显示文件夹树，默认只展开一级文件夹；箭头可展开/收起子目录。点击文件夹时，主区域只加载并显示该目录的直接子目录和本目录照片（不递归），照片按拍摄时间从早到晚排列；点击子文件夹继续进入下一层，滚动到底再加载本目录的下一页照片。再次点击当前文件夹会重新载入。
- **相册**：恢复左侧相册入口，列出当前 DSM 账号可访问的相册；打开后显示相册条目。Synology Photos 1.9.1 没有共享空间相册接口，因此相册来自账号可访问的相册。
- **人物**：点击「人物」时先读取共享空间人物总数，再读取人物列表与缩略图信息；向下滚动会自动加载下一页人物，并按人物 ID 加载 `type=person` 头像（演示模式使用彩色姓名头像）。
- **收藏、最近添加**、**视频 / 照片 / 实况照片** 媒体类型筛选。
- **搜索**：在共享空间中按文件名、地点、相机型号与描述搜索，结果按日期分组；搜索接口使用 GET，不再因参数错误报错。
- 照片页不显示个人空间，也没有个人空间/共享空间手动切换。
- 左侧栏采用半透明毛玻璃（模糊背后内容），右侧列表、查看器与信息面板使用更深的深色画布，风格参考 DeepSeek Harness；照片列表的年月分组标题栏与登录界面也使用同一深色调，浅色模式下自动切换为浅色半透明侧栏。
- 网格缩放滑杆、前进/后退历史、右键菜单、悬浮信息、实况/视频时长角标。
- 双击顶部工具栏空白区域可最大化窗口，再次双击还原。
- 单击立即选中（仅蓝色边框，无额外勾选标识），双击在主窗口右侧打开大图，不创建独立窗口；按 Esc 返回列表时保持原来的滚动位置。
- 列表使用带阻尼的平滑滚动：鼠标滚轮逐格滚动会缓动减速，触控板仍保留系统原生惯性与边缘回弹。
- 照片网格支持方向键：←/→ 逐张切换，↑/↓ 按行切换，选中项会自动滚动到可见区域；PageUp/PageDown 向前/向后翻页滚动。
- 支持单选、⌘ 多选、⇧ 连选、全选与批量操作。

### 查看器
- 双击照片在主窗口右侧内联展示，不新开窗口；全屏状态下自动收起侧栏，关闭后恢复。
- 查看大图时点击左侧栏的任意目录，会自动退出查看器并切回列表，展示该目录的照片。
- 查看器不显示独立顶部栏；收藏、信息、导出、胶片带和更多操作在主窗口顶部工具栏中。
  全屏使用 `⌃⌘F`，关闭使用 `Esc`，不再放置全屏/关闭按钮。
- 信息面板是详情区内部的右侧面板，不再使用系统 `.inspector` 分栏，所以顶部工具栏保持一条连续的横条。
- 照片名称、时间和地点只在信息面板中显示。
- 深色沉浸式界面，类似「照片」App 的查看体验；HDR 增益图照片会先展开增益图再交给 AppKit 显示，按显示器能力呈现 HDR/EDR。
- 先加载大尺寸缩略图，再在后台渐进加载原图；原图下载失败时自动回退大图。
- 双指捏合缩放、鼠标滚轮（或触控板双指滚动）以光标为中心缩放、拖拽平移、双击 1×/2.4× 切换；←/→ 切换照片，Esc 关闭。
- 底部胶片带可快速跳转；`I` 打开右侧元数据面板，`F` 切换收藏。
- 幻灯片播放：点击查看器工具栏的播放按钮或按 `P`，每 5 秒切换到下一张照片（跳过视频），显示方式与普通查看器一致（先大缩略图、再加载原图）；到达已加载列表末尾时会自动加载下一页继续。按 `P` 暂停/继续，`Esc` 关闭查看器并结束播放。
- 视频：优先使用 `SYNO.FotoTeam.Streaming` 在线播放；失败时通过带鉴权的下载接口
  保存原片到临时目录再播放，兼容更多 NAS 证书配置。
- 演示模式视频提供带进度条和 Ken Burns 动效的预览。

### 信息、导出、删除与相册
- 右键「添加到相册…」：可以把当前选中照片加入已有相册，或输入名称新建相册后加入。
- 多选时右键任一已选照片，会把所有选中项一起加入。
- 相册列表支持右键重命名和删除；删除相册不会删除其中的照片。
- 相册照片列表支持右键「从相册中移出」，只解除相册关联，不删除文件。
- 选中照片后按 `⌘⌫` 或 `Del`（笔记本为 `Fn+Delete`）删除；会先弹出确认，确认后通过 `SYNO.FotoTeam.Browse.Item` v7 的 `delete` 删除。
- 删除后从列表移除；查看器中删除当前照片会自动切到下一张或关闭。
- 若共享文件夹启用了 DSM 回收站，可在回收站恢复；没有回收站时会永久删除。
- 右侧信息面板：拍摄时间、添加时间、尺寸、大小、相机、镜头、光圈、快门、
  ISO、焦距、地点、坐标、标签、描述与相关人物。收藏、导出、查看、复制按钮带悬停高亮。
- 单张导出使用保存面板；多选导出使用文件夹选择器，原图逐个下载并自动重命名
  冲突文件。演示模式导出为 JPEG，视频导出封面图。
- 可一键复制文件名。

### 快捷键

| 快捷键 | 操作 |
| --- | --- |
| `⌘F` | 聚焦搜索框 |
| `⌘↩` | 在查看器中打开所选照片 |
| `⌘I` | 显示/隐藏信息面板 |
| `⌘L` | 收藏/取消收藏所选 |
| `⇧⌘E` | 导出所选 |
| `⌘⌫` / `Del`（`Fn+Delete`） | 删除所选照片 |
| `⌘R` | 刷新 |
| `⌘=` / `⌘-` / `⌘0` | 放大/缩小/恢复缩略图 |
| `←` / `→` | 查看器中上一张/下一张 |
| `I` / `F` / `P` / `Esc` | 查看器中信息/收藏/幻灯片/关闭 |
| `⌥⌘P` | 在已打开的查看器中播放/暂停幻灯片 |
| `⌃⌘F` | 进入/退出全屏 |
| `⌘,` | 设置 |

（`⌘A` 保留给文本选择；网格的全选请使用「照片 → 全选」菜单。）

### 缓存与加载

- 缩略图：内存缓存最多 600 张、约 320 MB；磁盘缓存上限 1.5 GB，保存 30 天。
- 原图：单独的内存缓存（30 张、约 384 MB）和磁盘目录，磁盘上限 4 GB，保存 14 天。
- 超配额时按文件最近访问时间清理最久未用的图片；启动时、以及每写入 50 张后自动维护。
- 缓存键包含服务器、空间、条目 ID、拍摄时间、群晖 `cache_key` 和尺寸，NAS 重新索引后自动失效；同名但拍摄时间不同的照片不会共用缩略图。
- 网格预取和实际请求统一使用 `medium` 尺寸，最多预取 40 张、4 路并发；全局图片网络请求上限为 6 路，避免压垮慢速 NAS。
- 同一张图的并发请求会合并；磁盘命中时刷新访问时间，供 LRU 清理使用。
- 人物头像与普通缩略图共用同一套缓存、全局并发控制与失败退避；缓存键包含人物 ID 和人物列表返回的 `cache_key`，更换头像后会重新请求。
- 加载失败采用指数退避（5 秒起，最长 60 秒）；任一张缩略图请求成功后立即清空失败记录。查看器加载失败会显示错误与「重试」，App 重新激活时也会自动重试。
- 断网恢复后重新激活 App 会自动重试失败的图片。缩略图/原图请求遇到登录会话失效会自动重新登录；只有需要重新输入密码或 OTP 时才会回到登录界面。
- 所有已认证的浏览、图片和写入请求遇到会话错误（106/107/119）、群晖重启后文件夹接口误报的 803，以及 HTTP 401/403 时，会自动重新登录并只重试一次。群晖重启后重登仍返回 803，或 403 重登后仍失败，则按权限/访问错误提示。
- 设置页显示缩略图 + 原图的总缓存占用，可手动刷新大小或清除。
- 注意：时间线、文件夹和相册的**条目列表 API 结果暂未缓存**；图片缓存不改变这些列表请求的耗时。

### 其他
- 设置窗口：分组方式、缩略图大小、启动时信息面板、缓存占用/清理、账号管理。
- 缩略图使用内存 + 磁盘两级缓存（可清理），并支持并发去重。
- 偏好（分组、缩放、信息面板）持久化到 UserDefaults。
- 中文界面，跟随系统深色/浅色外观；查看器固定深色。

## 截图

| 登录 | 查看器 + 信息 |
| --- | --- |
| ![登录](docs/screenshots/login.png) | ![查看器](docs/screenshots/viewer.png) |

| 人物 | 搜索 |
| --- | --- |
| ![人物](docs/screenshots/people.png) | ![搜索](docs/screenshots/search.png) |

<p align="center"><img src="docs/screenshots/settings.png" width="600" alt="设置" /></p>

## 环境要求

- macOS 14 Sonoma 或更高版本。
- 构建建议使用 Xcode 15+ 与 Swift 5.9+（本项目在 Swift 6.4 / macOS 27 上开发）。
- NAS 需要 DSM 7.x，并安装、启用了 **Synology Photos** 套件（不兼容旧版 Photo Station）。已在 Synology Photos 1.9.1 上验证。
- 登录账号需要具备访问共享空间的权限。
- 若启用了两步验证，请准备好身份验证器。
- 照片浏览只读取共享空间；相册列表来自当前账号可访问的相册（API 未提供共享空间相册接口）。

## 构建与运行

```bash
# 构建 .app（默认 debug）
./scripts/build_app.sh

# 或构建 release
./scripts/build_app.sh release

# 生成可分发包 dist/MyPhotos-1.0.0.zip
./scripts/package.sh

# 构建并安装到 /Applications（推荐）
./scripts/install.sh

# 仅运行构建产物
open build/MyPhotos.app
```

> 后续开发约定、API 细节和 UI 不变量见 [AGENTS.md](AGENTS.md)。

> 如果通过 Launchpad/Dock 启动，请先执行 `./scripts/install.sh` 覆盖
> `/Applications/MyPhotos.app`，否则可能仍在运行旧版本。

也可以直接用 Xcode 打开 `Package.swift`，选择 `MyPhotos` scheme 运行。
应用资源包由 SwiftPM 生成，`scripts/build_app.sh` 会把它和 Info.plist、图标一起
组装成可运行的 `.app`。

运行测试：

```bash
swift test
# 在受限的沙盒/CI 环境中可追加：
swift test --disable-sandbox
```

图标可重新生成：

```bash
swift scripts/make_icon.swift
```

> 构建产物使用 ad-hoc 签名，没有经过 Apple 公证。首次打开时如果被 Gatekeeper
> 拦截，请在 Finder 中右键 → 打开，或在「系统设置 → 隐私与安全性」中允许。
> 仓库中提供的发布包为 Apple Silicon (arm64)；Intel Mac 可从源码重新构建。

## 连接群晖 NAS

1. 在 DSM 套件中心安装并打开 **Synology Photos**，确认已启用相册索引。
2. 在 DSM 控制面板中确认账号有访问权限；如需两步验证请准备验证器。
3. 在客户端填写服务器地址，例如：
   - `https://192.168.1.10:5001`（DSM HTTPS 默认端口）
   - `http://192.168.1.10:5000`（DSM HTTP 默认端口）
   - `https://photos.example.com`（反向代理到 DSM/Photos）
   - `https://nas.example.com/photo`（Photos 登录门户路径）
4. 如果 NAS 使用自签名证书，勾选「信任自签名证书」。
5. 点击「连接」。需要 OTP 时会自动切换为验证码输入界面。
6. 没有 NAS 时点击「浏览演示图库」即可体验全部界面和主要交互。

### 工作原理

- 登录：`SYNO.API.Auth`，`session=webui`、`format=cookie`、
  `enable_syno_token=yes`；之后的请求使用 `Cookie: id=<sid>` 与
  `X-Syno-Token` 头。
- 入口探测：依次请求 `/webapi/entry.cgi` 与 `/photo/webapi/entry.cgi`
  上的 `SYNO.Foto.Browse.Item`，选择可用入口。
- 浏览：全部使用 `SYNO.FotoTeam.Browse.Item` / `Folder` / `Person` /
  `RecentlyAdded`，时间线、文件夹、人物、媒体筛选均限定在共享空间。
- 搜索：`SYNO.FotoTeam.Search.Search`；共享空间收藏：`SYNO.FotoTeam.Browse.Item` v7
  的 `set_favorite` 与 `favorite_only`（1.9.1 没有 `SYNO.FotoTeam.Favorite` 列表接口）。
- 相册写入：`SYNO.Foto.Browse.NormalAlbum` 的 `add_item` / `delete_item` / `create`；
  相册改名/删除使用 `SYNO.Foto.Browse.Album` 的 `set_name` / `delete`；相册列表来自
  `SYNO.Foto.Browse.Album`。
- 相册条目：与 Photos 网页版一致，直接请求 `SYNO.Foto.Browse.Item` v7 `list`，
  使用 `album_id`、`sort_by`、`sort_direction`，不再试探共享空间或 `id` 别名。
- 缩略图：Photos 网页版路由 `/synofoto/api/v2/{t|p}/Thumbnail/get`（`id` 用 unit ID，
  `type`/`size`/`cache_key` 按网页版做 JSON 字符串编码）；原图：
  `SYNO.FotoTeam.Download`，若返回 ZIP 会自动解包。
- 视频：`SYNO.FotoTeam.Streaming`；失败时回退 `SYNO.FotoTeam.Download`。
- 会话过期（错误码 106/107/119，或 HTTP 401/403）会自动重新登录并重试一次。共享空间文件夹接口在 NAS 重启后也可能用 803 表示旧会话失效；同样会重新登录并重试一次。重登后仍失败则按权限或访问错误提示。

接口实现参考了社区整理的非官方文档：

- [arran4/SynologyPhotosAPI](https://github.com/arran4/SynologyPhotosAPI)
- [N4S4/synology-api](https://github.com/N4S4/synology-api)

完整的接口、参数和功能触发时机见 [docs/API.md](docs/API.md)。

## 测试

`Tests/MyPhotosCoreTests` 包含 62 个 XCTest，覆盖：

- `PhotoItem` / 文件夹 / 人物 / EXIF / GPS 的容错 JSON 解码；
- 按年、月、日分组及中文标题；
- 演示图库的分页、文件夹、人物、收藏、搜索、视频与缩略图；
- 服务器地址规范化；
- 基于 `URLProtocol` 的模拟 NAS HTTP 测试：登录参数、入口回退、
  OTP、错误密码、会话过期重登、NAS 重启后的 803 重登与持续 803 权限提示、相册条目参数、缩略图/原图请求、收藏接口、删除项目、
  相册新建/添加/移出/重命名/删除，以及人物 count → list → 人物缩略图请求。

`Tests/MyPhotosAppTests` 包含 4 个 XCTest，覆盖 AppModel 点击文件夹时只读取
该目录的直接子目录与本目录照片，以及切换菜单时清空旧列表、重复点击当前菜单重新加载、
点击人物菜单后加载人物列表，以及幻灯片跳过视频并自动加载下一页。

> 已在真实 NAS（Synology Photos 1.9.1）上完成主要浏览、缓存、查看器和相册接口联调；
> 不同 DSM 版本、账号权限和证书配置仍可能需要适配。建议真机验证：登录 + 两步验证、
> 自签名证书、多账号权限、共享空间、收藏 API（部分 DSM 版本没有
> `SYNO.Foto.Favorite`）、原图 ZIP 下载、视频流播放与回退。遇到接口差异时，
> `SynologyService.swift` 中的错误与参数日志可以帮助定位。

## 已知限制

- 支持删除（移至 DSM 回收站）、添加到已有相册/从相册移出、新建/重命名/删除相册；
  不支持上传、修改相册封面、智能相册、分享链接或共享相簿口令。
- 照片页有意只展示共享空间；相册使用账号可访问的相册。需要口令的共享相簿不在此版本中。
- 共享空间收藏使用 `SYNO.FotoTeam.Browse.Item` v7 的 `set_favorite` /
  `favorite_only` 接口；旧版 Photos 不支持时会自动隐藏收藏栏。
- 不支持 DSM 6 的 Photo Station；仅面向 DSM 7 + Synology Photos。
- 不支持多账号同时登录；一个窗口对应一个已保存账号。
- 人物识别结果完全依赖 NAS 端「人物」功能；未启用时人物页为空。
- 预览使用 NAS 生成的缩略图；原图导出保持原格式，不进行 HEIC 转码。
- 在线视频播放受 NAS 证书与转码状态影响；失败时会下载原片后播放，
  大视频可能需要等待。
- 非官方 API，DSM 升级后可能需要适配；请自行评估使用风险。
- 仅提供简体中文界面。

## 项目结构

```
Sources/
  MyPhotosCore/                 # 可测试的核心模块
    API/SynologyService.swift     # 登录、入口探测、浏览/搜索/缩略图/下载
    API/SynologyError.swift
    Models/PhotoItem.swift        # 容错解码的 API 模型
    Models/Collections.swift      # 文件夹、人物（及核心相簿模型）
    Models/LibraryScope.swift
    Services/PhotoLibraryService.swift
    Services/ThumbnailStore.swift # 内存 + 磁盘缓存、并发去重
    Demo/                         # 演示图库、内置照片、程序化插画
    Auth/CredentialStore.swift    # 钥匙串 + 账号设置
    Support/Grouping.swift        # 日期分组、格式化
  MyPhotos/                     # SwiftUI 应用
    App/                          # @main、主窗口、菜单命令
    State/AppModel.swift          # 会话、导航、选择、收藏、导出
    Views/                        # 登录、侧边栏、网格、查看器、信息、设置
    Components/                   # 主题、缩略图、元数据、搜索框
Resources/
  Info.plist, AppIcon.icns
Tests/MyPhotosCoreTests/        # 62 个单元/HTTP 测试
Tests/MyPhotosAppTests/         # 4 个 AppModel 回归测试
scripts/
  build_app.sh                    # 构建并组装 .app
  make_icon.swift                 # 生成 AppIcon.icns
docs/screenshots/                 # README 截图
```

## 演示图库

演示图库包含 84 个条目（照片/实况/视频）、10 个共享空间文件夹、
5 个人物和 10 个收藏，用于演示共享空间浏览。示例照片来自 Picsum/Unsplash，仅用于界面演示；
完整摄影师名单见 [CREDITS.md](CREDITS.md)。登录页主视觉、App 图标与演示视频
封面动效由本项目生成。

## 许可证

代码以 [MIT License](LICENSE) 发布。演示摄影作品按 Unsplash License 使用，
详见 [CREDITS.md](CREDITS.md)。Synology、Synology Photos、DSM 是其各自的商标。
