# MyPhotos 网络接口文档

本文档根据当前源码（主要是 `Sources/MyPhotosCore/API/SynologyService.swift` 和
`Sources/MyPhotos/State/AppModel.swift`）整理，描述 MyPhotos 在真实 NAS 模式下会发出的
Synology Photos Web API 请求、参数和触发时机。DSM / Synology Photos 的接口不是官方公开
契约，本文档是“当前实现实际怎么请求”的记录，不是 Synology 官方 API 文档。已用
Synology Photos 1.9.1 的网页版核对过相册条目、缩略图等部分请求；其他 DSM 版本可能需要适配。

下文用 `<...>` 表示占位符，省略了真实的 sid、SynoToken、密码和 URL 百分号编码。
接口名称中的 `{prefix}` 展开规则见 1.2 节。

---

## 1. 公共约定

### 1.1 服务器地址和入口

- 用户填写的服务器地址会先规范化：缺少 scheme 时补 `https://`，去掉末尾的
  `webapi` / `photo` 路径后缀以及 query、fragment，但保留反向代理前缀。
- 候选根路径依次为：

  ```text
  {base}/webapi
  {base}/photo/webapi
  ```

- 登录时依次用候选根路径请求 `/auth.cgi`。登录成功后会执行一次入口探测
  （见 2.2 节），把可用的根路径保存为 `photoRoot`；之后的 API 请求都使用
  `{photoRoot}`。文中的 `{root}` 均指这个 `photoRoot`。

- 名字形如 `SYNO.FotoTeam.*` 的接口属于共享空间，`SYNO.Foto.*` 属于个人空间。
  当前界面的时间线、文件夹、人物、媒体筛选、最近添加、搜索和收藏都只用共享空间；
  相册列表和相册读写接口属于账号的相册 API（`SYNO.Foto.*`），相册条目的来源见 4.2。

### 1.2 空间前缀

`PhotoSpace.apiPrefix` 的映射：

| 空间 | `PhotoSpace` | API 前缀 |
|---|---|---|
| 共享空间 | `.team` | `SYNO.FotoTeam` |
| 个人空间 | `.personal` | `SYNO.Foto` |

服务层用 `"{space.apiPrefix}.Browse.Item"` 的形式拼接接口名。

### 1.3 登录态

登录成功后，`SynologyService` 在内存中保存：

- `sid`：登录响应的 `data.sid`
- `synoToken`：登录响应的 `data.synotoken`
- `photoRoot`：探测成功的根路径

之后的已认证 POST 请求使用：

```http
Cookie: id=<sid>
X-Syno-Token: <token>
User-Agent: MyPhotos/1.0 (macOS)
Accept: application/json, text/plain, */*
```

并且表单里自动附带 `_sid=<sid>`。GET 请求使用同样的 Cookie、`X-Syno-Token`、
User-Agent（Accept 为 `*/*`），但 `_sid` 放在 query 中。

### 1.4 JSON 请求的发送方式

绝大多数 JSON 接口是 `POST {root}/entry.cgi`，例子：

```http
POST {root}/entry.cgi?api=SYNO.FotoTeam.Browse.Item&version=7&method=list&SynoToken=<token>
Content-Type: application/x-www-form-urlencoded; charset=UTF-8
Cookie: id=<sid>
X-Syno-Token: <token>

version=7&offset=0&limit=200&additional=<...>&_sid=<sid>
```

- `api`、`version`、`method` 在 URL query 中；`SynoToken` 也在 query 中。
- 业务参数放在 form body，`_sid` 也作为表单字段。
- 多数列表接口的 `version` 同时也在 body 中（实现上 `version` 属于 `params`）。
- 例外：登录、登出直接 POST 到 `{root}/auth.cgi`，`api` / `version` / `method` 在 body；
  入口探测的 body 不含 `api` / `version` / `method`；`get_exif` 的 version 只在 query。
- 请求头 `Content-Type` 为 `application/x-www-form-urlencoded; charset=UTF-8`。

### 1.5 响应包

JSON 响应统一是 DSM 包装：

```json
{ "success": true, "data": { ... } }
```

或：

```json
{ "success": false, "error": { "code": 106 } }
```

代码会读取 `data.list`、`data.total` / `data.count` 等字段。HTTP 状态码非 2xx 会被当作
`SynologyAuthError.http(status)`。缩略图和原图接口返回二进制；如果响应以 `{` 开头并带
`error.code`，会被当作 `DSMServerError`。

### 1.6 分页和 `additional`

列表分页统一使用 `offset`、`limit`，返回页中：

- `total` 优先取 `data.total`，其次 `data.count`（都是可选字段）
- `hasMore = total != nil ? (offset + list.count < total) : (list.count >= limit)`
- 团队时间线可能没有 `total` / `count`，这时根据当前页是否被填满来判断是否还有下一页。

界面常规一页的 `limit` 是 **200**（`AppModel.pageSize`）；加载更多时 `offset = items.count`。
文件夹的直接子目录列表和目录预取使用 500，收藏 ID 预取使用 2000，人物列表每页 100
（见 3.4）。

条目列表的 `additional` 有三套：

| 用途 | 值 |
|---|---|
| 常规（时间线、文件夹、媒体、收藏、最近添加） | `["thumbnail","resolution","orientation","exif","tag","description","gps","address","person","favorite","video_meta"]` |
| 相册条目 | 在常规列表基础上再加入 `video_convert`、`provider_user_id`（共 13 项，见 4.2） |
| 参数被拒后的精简重试 | `["thumbnail","resolution","orientation"]` |

人物列表的 `additional` 只有 `["thumbnail"]`，并带 `show_more=false`、`show_hidden=false`。

常规条目列表收到错误 `101` 时，会**用同一 API 再请求一次**，只把 `additional` 换成
精简列表。其他接口参数见各节。

条目里的 `additional.thumbnail.unit_id` 是缩略图、下载、视频要使用的 **unit ID**，
不一定等于顶层 `id`；`additional.thumbnail.cache_key` 会作为缩略图的 `cache_key` 参数。

---

## 2. 登录、探测和会话

### 2.1 登录

**触发**：首次连接、保存的账号自动登录、OTP 提交。登录是未认证请求。

```http
POST {root}/auth.cgi
Content-Type: application/x-www-form-urlencoded; charset=UTF-8

api=SYNO.API.Auth
version=6
method=login
account=<username>
passwd=<password>
session=webui
format=cookie
enable_syno_token=yes
client=browser
[otp_code=<验证码>]
```

| 参数 | 值 |
|---|---|
| `api` | `SYNO.API.Auth` |
| `version` | `6` |
| `method` | `login` |
| `account` | 账号 |
| `passwd` | 密码 |
| `session` | `webui` |
| `format` | `cookie` |
| `enable_syno_token` | `yes` |
| `client` | `browser` |
| `otp_code` | 仅在提交两步验证码时附带 |

成功时读取 `data.sid`、`data.synotoken`（`data.did` 也在响应里，但当前客户端不使用）。
登录失败的错误码映射：

| 登录错误码 | 客户端处理 |
|---|---|
| `400` | 账号或密码错误 |
| `401` / `402` | 账号已停用/访客账号已停用 |
| `403` / `404` | 未带 `otp_code` 时进入 OTP 界面；带 `otp_code` 时提示验证码错误 |
| `407` | 当前 IP 被禁止访问 |

### 2.2 登录后的入口探测

登录成功拿到 sid 后，为了确认 `SYNO.Foto` 到底位于哪个根路径，会发送：

```http
POST {candidateRoot}/entry.cgi?api=SYNO.Foto.Browse.Item&version=1&method=list&SynoToken=<token>
Content-Type: application/x-www-form-urlencoded; charset=UTF-8
Cookie: id=<sid>
X-Syno-Token: <token>

offset=0&limit=1&additional=["thumbnail"]&_sid=<sid>
```

- 依次尝试 `/webapi`、`/photo/webapi`。
- `success: true` 或除 `102/103/104/105` 之外的错误都认为该入口可用；`105` 也认为该入口存在
  （只是当前账号没有权限）。`102/103/104` 继续尝试下一个入口。
- 全部尝试失败时仍使用登录用的第一个根路径作为兜底。

### 2.3 自动重新登录

以下响应视为“可能需要重新登录”：

| 错误 | 含义 |
|---|---|
| 错误码 `106` | 会话超时 |
| 错误码 `107` | 会话被中断（例如重复登录） |
| 错误码 `119` | 会话失效（sid 不存在） |
| 错误码 `803` | 共享空间文件夹无权限；**NAS 重启后旧会话也可能返回 803** |
| HTTP `401` / `403` | 受保护接口的认证/授权失败；缩略图的候选前缀和旧路由先按既有逻辑回退，仍失败才重登 |

JSON API 的 `apiData` / `apiDataGET` / `apiSuccess` / `apiRawData`，以及缩略图和原图的
GET 请求，遇到上述错误会：

1. 清空当前 `sid` / `synoToken` / `photoRoot`（`favoriteCache` 也清空）。
2. 用相同账号密码再次调用 2.1 的登录接口，重新做入口探测。
3. **只重放一次**原请求。重放、参数形状回退和路由回退都不再触发二次登录，因此不会循环。
4. 重登后仍返回 `803`，显示“没有该共享空间文件夹的访问权限（代码 803）”；重登后 HTTP 401/403 仍存在，则按访问失败提示。
   如果重登需要 OTP、密码错误或账号被禁用，会通知应用回到登录界面；纯网络错误不会让用户登出。

例外：`101` 的“精简 additional 再试一次”是列表接口自己的逻辑；搜索的引号/无引号关键词
回退见 3.5 节。

### 2.4 退出登录

**触发**：设置里退出当前账号 / 切换账号。

```http
POST {root}/auth.cgi
Content-Type: application/x-www-form-urlencoded; charset=UTF-8
Cookie: id=<sid>
X-Syno-Token: <token>

api=SYNO.API.Auth&version=6&method=logout&session=webui&_sid=<sid>
```

请求使用 `try?`，即使网络失败也会清空本地 sid/token/photoRoot/favoriteCache。

---

## 3. 目录、导航和图库列表

### 3.1 启动 / 手动刷新时并行加载的目录

登录成功后（以及手动刷新）会并行请求：

| 功能 | API | 版本 | method | 参数 |
|---|---|---|---|---|
| 共享空间文件夹根列表 | `SYNO.FotoTeam.Browse.Folder` | 2 | `list_parents` | `offset=0&limit=500` |
| 相册列表 | `SYNO.Foto.Browse.Album` | 5 | `list` | `offset=0&limit=500` |

然后请求收藏 ID（见 5.1）并加载当前时间线第一页。目录请求失败时对应列表保留为空，
不会阻塞其他请求；相册列表不带 `sort_by`（Photos 1.9.1 的相册列表会拒绝）。
人物列表不在启动时加载，只在点击“人物”菜单时按 3.4 节的 count → list 顺序请求。

**文件夹根列表的兼容回退**：`list_parents` 返回 `103` 时，改用：

```http
api=SYNO.FotoTeam.Browse.Folder&version=2&method=list
offset=0&limit=500&id=0
```

### 3.2 文件夹展开和单层加载

**展开箭头**（某个文件夹节点尚未缓存子目录时）：

```http
api=SYNO.FotoTeam.Browse.Folder&version=2&method=list
offset=0&limit=500&id=<parentFolderID>
```

返回的 `data.list` 是该文件夹的子目录，客户端把每条记录的 `space` 设为 `.team`。

**点击文件夹**（第一层或任意子目录）只加载这一层，不请求孙目录和后代目录的照片。
客户端同时发两个请求：

1. 本文件夹的直接子目录列表：

   ```http
   api=SYNO.FotoTeam.Browse.Folder&version=2&method=list
   offset=0&limit=500&id=<当前文件夹ID>
   ```

   响应 `data.list` 就是当前目录的直接子目录。当前实现只请求这一页（最多 500 个），
   不按 `offset` 对文件夹列表分页。

2. 本目录自己的照片第一页：

```http
api=SYNO.FotoTeam.Browse.Item&version=7&method=list
folder_id=<folderID>
sort_by=takentime
sort_direction=asc
offset=0
limit=200
additional=<常规 additional>
```

   这里的 `folder_id` 只返回该目录本身的照片；客户端不再遍历后代目录。向下滚动时
   由普通 `loadMore` 以 `offset=已显示数量`、`limit=200` 请求下一页。

3. 返回的直接子目录显示在主区域顶部的“子文件夹”卡片区（以及侧边栏缓存中），
   本目录照片按接口顺序显示在其下方。点击子文件夹卡片会把它设为当前文件夹，
   再对它的 id 执行同样的“直接子目录 + 本目录照片”两个请求；孙目录仍不会提前加载。
4. 搜索结果激活时不会显示文件夹卡片；`currentFolderChildren` 只在未搜索且当前范围
   是 `.folder` 时返回。其余 tab 保留现有照片列表。

**再次点击当前文件夹**会重新加载这一层（先显示“正在刷新文件夹…”）。

### 3.3 时间线（所有照片）

**触发**：启动、点击“所有照片”、侧边栏切换。

```http
api=SYNO.FotoTeam.Browse.Item&version=7&method=list
offset=<0, 200, ...>
limit=200
additional=<常规 additional>
```

没有额外筛选参数，也没有 `sort_by`（共享空间时间线使用服务端默认排序）。
团队时间线响应通常没有 `total` / `count`，因此工具栏不显示总数，翻页依据当前页是否
达到 `limit`。首页加载后会把前 60 项交给预取器，实际预取前 40 项：`size=m`、并发 4。

### 3.4 介质筛选、人物照片和最近添加

**介质筛选**：点击侧边栏“照片 / 视频 / 实况照片”时，在时间线请求上加 `type`：

```http
api=SYNO.FotoTeam.Browse.Item&version=7&method=list
type=photo        # video / live 同理
offset=<...>&limit=200&additional=<常规 additional>
```

**某个人的照片**：点击人物后：

```http
api=SYNO.FotoTeam.Browse.Item&version=7&method=list
person_id=<personID>
offset=<...>&limit=200&additional=<常规 additional>
```

**人物页（点击“人物”菜单）**：先请求总数：

```http
api=SYNO.FotoTeam.Browse.Person&version=1&method=count
show_more=true&show_hidden=false
```

再用返回的 `data.count` 作为总数，请求人物列表第一页（`limit=100`，列表项带缩略图信息）：

```http
api=SYNO.FotoTeam.Browse.Person&version=1&method=list
additional=["thumbnail"]&offset=0&limit=100
show_more=false&show_hidden=false
```

点击菜单时先请求这一页；`data.count` 用于界面显示总数。`data.list[].additional.thumbnail.cache_key`
会解码到 `PhotoPerson.thumbnailCacheKey`，头像请求见 7.1（`type="person"`、`id=<personID>`）。
人物列表不再通过取人物第一张照片来生成头像。count / list 返回 `102/103/105` 时客户端把
人物列表当作空，而不是报错。

**人物自动翻页**：人物网格滚动到最后一张卡片露出时，客户端自动请求下一页，沿用同一 list
参数并把 `offset` 增加 100、`limit` 仍为 100；不重复请求 count。加载完成后继续按同样方式
加载，直到已加载数量达到 `data.count`，或某页为空/不足 100 条（或只返回已显示过的人物）。
工具栏在用 count 总数大于已加载数量时显示 `已加载 / 总数 人`。加载更多失败时停止继续请求
并显示错误信息；重新点击“人物”或刷新会从头开始第一页。

**最近添加**（点击“最近添加”）：

```http
api=SYNO.FotoTeam.Browse.RecentlyAdded&version=6&method=list
offset=<...>&limit=200&additional=<常规 additional>
```

只走这个接口，失败直接向界面报错，不再回退到 `Browse.Item` 或本地排序切片。

### 3.5 搜索

**触发**：搜索框输入停顿约 320ms 或按回车提交；只搜索共享空间，每页 200。

```http
GET {root}/entry.cgi?api=SYNO.FotoTeam.Search.Search&version=1&method=list_item
    &offset=0&limit=200
    &keyword=<搜索结果关键词，优先带双引号>
    &additional=["thumbnail"]
    &_sid=<sid>
Cookie: id=<sid>
X-Syno-Token: <token>
```

- **必须用 GET**，用 POST 会返回 120。
- `additional` 只允许 `["thumbnail"]`；传完整的 Browse.Item additional 会返回 120。
- `keyword` 先尝试 `"关键词"`（字符串本身带英文双引号），失败或结果为空时再尝试去掉引号的原词。
- `total` / `count` 同样用于 `hasMore`。

### 3.6 列表接口参数速查

除特别注明外，以下均为 `POST {root}/entry.cgi` 的 `list` 方法，`version=7`，并带
`offset`、`limit`、`additional=<常规 additional>`：

| 范围 | API | 额外参数 |
|---|---|---|
| 时间线 | `SYNO.FotoTeam.Browse.Item` | 无 |
| 介质筛选 | `SYNO.FotoTeam.Browse.Item` | `type=photo` / `video` / `live` |
| 人物照片 | `SYNO.FotoTeam.Browse.Item` | `person_id=<id>` |
| 文件夹照片 | `SYNO.FotoTeam.Browse.Item` | `folder_id=<id>`、`sort_by=takentime`、`sort_direction=asc` |
| 收藏页面 | `SYNO.FotoTeam.Browse.Item` | `favorite_only=true` |
| 相册条目 | `SYNO.Foto.Browse.Item` | `album_id=<id>`、`sort_by="takentime"`、`sort_direction="asc"`、相册版 additional |
| 搜索 | `SYNO.FotoTeam.Search.Search` v1 | GET，`keyword`、`additional=["thumbnail"]` |
| 最近添加 | `SYNO.FotoTeam.Browse.RecentlyAdded` v6 | 无 |
| 文件夹根 / 子目录 | `SYNO.FotoTeam.Browse.Folder` v2 | 见 3.1、3.2 |

---

## 4. 相册

相册数据来自账号可见的个人相册 API（`SYNO.Foto.Browse.*`），不区分共享空间。
相册列表在登录后的目录加载中已经取过（3.1 节的 `SYNO.Foto.Browse.Album` v5 `list`），
点击侧边栏相册时不调用 Album/get，而是直接取该相册的条目。

### 4.1 相册列表

```http
api=SYNO.Foto.Browse.Album&version=5&method=list
offset=0&limit=500
```

从 `data.list` 读取 `id`、`name`、`item_count` 等字段。`item_count` 在工具栏显示总数时使用。

### 4.2 相册条目

**触发**：点击某个相册（并对首次加载、加载更多都适用）。这是与网页版核对后得到的请求：

```http
POST {root}/entry.cgi?api=SYNO.Foto.Browse.Item&version=7&method=list
Cookie: id=<sid>
X-Syno-Token: <token>

version=7
album_id=<albumID>
sort_by="takentime"
sort_direction="asc"
offset=<0, 200, ...>
limit=200
additional=["thumbnail","resolution","orientation","exif","tag","description","gps","address","person","favorite","video_meta","video_convert","provider_user_id"]
_sid=<sid>
```

关键点：

- 只使用 **个人空间**的 `SYNO.Foto.Browse.Item`；不再请求 `SYNO.FotoTeam.Browse.Item`，
  也不再用 `id=<albumID>` 之类的别名，不做 6 组候选试探。
- `sort_by` 和 `sort_direction` 的值在网页版请求里是 **带引号的 JSON 字符串**
  （即表单里的值包含 `"`），`album_id` 是普通数字；当前客户端严格照此发送。
- `album_id` 使用相册 ID，`offset` 初始为 0，客户端每页 `limit=200`。
- 返回的条目通过 `decorate` 标记为 `.personal`。
- 客户端不再用缓存的 `item_count` 校验（也不做多组重试）；是否还有下一页仍按
  `total` / `count` 或当前页是否满页判断。
- `additional` 在网页版列出的 6 个字段之外，保留 MyPhotos 信息面板需要的
  `exif`、`tag`、`description`、`gps`、`address`、`person`、`favorite`。
- 如果该请求返回 `101`，仍会按 1.6 节用精简 `additional` 重试一次；会话错误按 2.3 节重登重试。

> 网页端在点击相册时还会调用 `SYNO.Foto.Browse.Album` v4 `get`（带 `flex_section`
> 等布局字段）和 `SYNO.Foto.UserInfo` v1 `get`（用于显示所有者信息）。本 app 不需要
> 网页的分段布局和用户信息，不发送这两个请求；相册条目本身就是上面的那一条请求。

### 4.3 添加照片到已有相册

**触发**：选择照片 →“添加到相册”→ 选已有相册。

```http
POST {root}/entry.cgi?api=SYNO.Foto.Browse.NormalAlbum&version=1&method=add_item
params: id=<albumID>, version=1, item/ids=<见下>
```

按固定顺序尝试 4 种参数形状，**任一种成功就停止**（全部失败则抛出最后一次错误）：

1. `item=[{"id":<itemID>,"type":"<PhotoItem.type.rawValue>"}, ...]`（`photo` / `video` / `live`）
2. `item=[{"id":<itemID>,"type":"photo"|"video"}, ...]`（`live` 作为 `photo`）
3. `item=[<itemID>, <itemID>, ...]`
4. `ids=[<itemID>, <itemID>, ...]`

其中第 1、2 项里的数组、第 3 项数组都会先被序列化为 JSON 字符串，再作为表单值。
照片先按 `item.id` 去重，顺序不变。添加成功后客户端会重新请求 4.1 的相册列表；如果当前
正在看该相册，还会重新加载其条目。

### 4.4 从相册移出照片

**触发**：相册内多选/单张 →“从相册中移出”。只解除相册关联，不删除照片文件。

```http
POST {root}/entry.cgi?api=SYNO.Foto.Browse.NormalAlbum&version=1&method=delete_item
params: id=<albumID>, version=1, ...
```

按顺序尝试 3 种形状，成功即停：

1. `item=[{"id":<itemID>,"type":"<PhotoItem.type.rawValue>"}, ...]`（`photo` / `video` / `live`）
2. `item=[<itemID>, ...]`
3. `ids=[<itemID>, ...]`

同样会对 `id` 去重；成功后本地移除条目并重新请求相册列表。

### 4.5 新建相册并添加照片

**触发**：“新建相册”并确认。

```http
POST {root}/entry.cgi?api=SYNO.Foto.Browse.NormalAlbum&version=1&method=create
params: name=<JSON 字符串形式的名字>, item=[<itemID>, ...], version=1
```

- `name` 是**带外层双引号的 JSON 字符串**，例如相册名“旅行”发送 `name="旅行"`。
- `item` 是去重后的 ID JSON 数组，例如 `[41,42]`。
- 成功后客户端重新请求相册列表，并提示新建成功。

### 4.6 重命名相册

```http
POST {root}/entry.cgi?api=SYNO.Foto.Browse.Album&version=1&method=set_name
params: id=<albumID>, version=1, name=...
```

1. 先发送原始名字：`name=新名字`
2. 如果第一次请求抛错（任意错误），再发送 JSON 引号形式：`name="新名字"`

也就是说当前实现对 `set_name` 是“原样，失败后用 JSON 字符串”两次请求。成功后刷新相册列表，
如果当前正打开该相册，界面标题也跟着更新。

### 4.7 删除相册

```http
POST {root}/entry.cgi?api=SYNO.Foto.Browse.Album&version=5&method=delete
params: id=[<albumID>], version=5
```

`id` 是 JSON 数组字符串（即使只有一个相册 ID 也带方括号）。只删除相册本身，不删除照片；
成功后本地移除该相册。

---

## 5. 收藏

### 5.1 启动/刷新时取收藏 ID 集合

**触发**：登录后的 `loadFavorites()`、手动刷新、收藏操作失败后的重新加载。

共享空间没有 `SYNO.FotoTeam.Favorite` 列表 API，所以用 `SYNO.FotoTeam.Browse.Item` v7
的 `list` 依次尝试三种参数（有任一成功就停止）：

| 顺序 | 方法 | 额外参数 |
|---|---|---|
| 1 | `SYNO.FotoTeam.Browse.Item` v7 `list` | `favorite_only=true` |
| 2 | 同上 | `favorite=[true]` |
| 3 | 同上 | `favorite=true` |

共同参数：`version=7`、`offset=0`、`limit=2000`、`additional=<常规 additional>`。
响应 `data.list` 中的 `id` 组成内存里的 `favorites` 集合。如果所有尝试都以
`102/103/104/105` 失败，则把收藏标为不可用并隐藏入口；网络等其他错误也不会隐藏入口。

### 5.2 收藏页面

点击“收藏”时走普通条目列表，不带上面的候选：

```http
api=SYNO.FotoTeam.Browse.Item&version=7&method=list
favorite_only=true
offset=<...>&limit=200&additional=<常规 additional>
```

### 5.3 收藏/取消收藏

**触发**：单张或选中的多张执行“收藏/取消收藏”。每个条目发一条请求，多选时顺序发送：

```http
POST {root}/entry.cgi?api=SYNO.FotoTeam.Browse.Item&version=7&method=set_favorite
params: id=[<itemID>], favorite=true|false, version=7
```

- `id` 是 JSON 数组，当前实现即使只有一项也写 `[<itemID>]`。
- 如果 `set_favorite` 返回 **103**，用相同参数改用同 API 的 `method=set` 再试一次。
- 成功后更新内存收藏集合。若当前在收藏页面且取消了收藏，会重新加载当前页；多选全部成功
  也会在收藏页面重新加载。

---

## 6. 删除照片/视频

**触发**：选中条目或查看器中按删除，并在确认框里确认。

```http
POST {root}/entry.cgi?api={prefix}.Browse.Item&version=7&method=delete
params: id=[<itemID>, ...], version=7
```

- 先按条目的 `space` 分组，再在组内去重、升序排序，每 **500** 个 ID 发一条请求。
  当前共享空间浏览得到的条目 `prefix=SYNO.FotoTeam`；相册条目被标为个人空间，
  因此从相册内删除时会用 `SYNO.Foto.Browse.Item`。
- `id` 是 JSON 数字数组，例如 `[101,102]`。
- 成功后本地移除条目并同步收藏缓存；没有“最近删除”API，回收站行为取决于 DSM 共享文件夹配置。
- 删除失败会恢复当前页面（重新请求当前列表），不会假装已删除。

---

## 7. 图片、原图、视频和 EXIF

### 7.1 缩略图（Photos 网页版路由）

**触发**：网格、信息面板、查看器胶片栏、预取调用 `thumbnailData(for:size:)`；人物头像调用
`personThumbnailData(for:space:)`（经 `ThumbnailStore.image(for:space:)` 缓存）。

```http
GET {baseURL}/synofoto/api/v2/{t|p}/Thumbnail/get
    ?id=<unitID>
    &cache_key=<JSON 编码的 additional.thumbnail.cache_key>
    &type=<JSON 编码的 unit>
    &size=<JSON 编码的 sm|m|xl>
    [&SynoToken=<token>]
Cookie: id=<sid>
X-Syno-Token: <token>
```

例如共享空间文件夹的照片：

```text
/synofoto/api/v2/t/Thumbnail/get
  ?id=51949&cache_key=%2251949_1623389541%22
  &type=%22unit%22&size=%22sm%22&SynoToken=<token>
```

人物头像也走这条网页路由，但**不带 `size`**，`id` 是人物 ID，`type` 是
JSON 编码的 `"person"`：

```text
/synofoto/api/v2/t/Thumbnail/get
  ?id=2277&cache_key=%2252387_1627687749%22
  &type=%22person%22&SynoToken=<token>
```

这里的 `{baseURL}` 是规范化后的服务器根地址（保留反向代理前缀），不能拼
`photoRoot`（`photoRoot` 可能带 `/webapi` 或 `/photo/webapi`）。

参数：

| 参数 | 值 |
|---|---|
| 路径段 | `t` = 共享空间，`p` = 个人空间 |
| `id` | 条目缩略图用 `unitID`（`additional.thumbnail.unit_id`，没有则 `item.id`）；人物头像用人物 `id` |
| `cache_key` | 有 `additional.thumbnail.cache_key` 时附带（人物头像取人物列表的同名字段）；值做 JSON 字符串编码（URL 中是 `%22...%22`） |
| `type` | 条目是 JSON 编码的 `"unit"`（`%22unit%22`）；人物头像是 `"person"`（`%22person%22`） |
| `size` | 仅条目缩略图：JSON 编码的 `"sm"` / `"m"` / `"xl"`；`small -> sm`、`medium -> m`、`large -> xl`。人物头像不带此参数 |
| `SynoToken` | 当前 token；与旧接口不同，不自动附加 `album_id` |

请求不带 `album_id`，也不带旧接口的 `api`、`version`、`method`、`mode`、`_sid`
query 参数；认证继续用 `Cookie: id=<sid>`，URL 中带 `SynoToken`。

**条目缩略图**的空间前缀选择：

1. 默认按 `item.space` 选择（`.team -> t`，`.personal -> p`）。
2. 相册条目由相册 API 返回时当前 `.space` 可能是 `.personal`，如果
   `owner_user_id == 0` 则表示它实际属于共享空间，优先使用 `t`。该判断只用于
   缩略图请求，不改变其它流程中的 `item.space`。
3. 正常只发 **1 条**请求；失败（非认证错误或返回内容不是图片）才尝试另一个前缀一次。
4. 网页路由不可用时回退到旧的 `{photoRoot}/entry.cgi?api={prefix}.Thumbnail` v2
   实现（保留旧空间和 ID 候选逻辑），并在当前 service 实例内记住该结果，后续缩略图
   直接走旧路由，避免每张都重复失败。
5. 会话错误（含 803）仍按 2.3 节重登并整体重试一次。

**人物头像**固定使用共享空间的 `t` 网页路由（`id=<personID>`、`type="person"`），不带
`size`，也不走旧 `entry.cgi` 回退；会话错误仍按 2.3 节重登并重试一次。

界面使用的尺寸：网格/信息面板/预取是 `m`，查看器和大预览是 `xl`。

### 7.2 原图下载

**触发**：查看器加载原图（通过 `ThumbnailStore.originalImage`）、单张/批量导出、视频流失败
后的下载回退。

```http
GET {root}/entry.cgi?api={prefix}.Download
    &version=2&method=download
    &unit_id=[<unitID>]
    &_sid=<sid>
    &SynoToken=<token>
Cookie: id=<sid>
X-Syno-Token: <token>
```

- 只按 `item.space` 对应的 `{prefix}.Download` 请求。
- `unit_id` 是 `[<unitID>]`（JSON 数组字符串），不是裸数字。
- 响应可以是图片/视频原始字节，也可能是 ZIP；客户端检测到 ZIP 后取其中最大的文件解包。
- 查看器原图加载失败时回退到 `size=xl` 的缩略图。
- 导出时每个选中条目单独请求一次同样的原图下载。

### 7.3 视频流

**触发**：查看器打开一个视频。`videoURL(for:)` 只负责拼出 URL（不会立即发 HTTP 请求），
随后 `AVURLAsset` 会用这个 URL 发 GET。

```http
GET {root}/entry.cgi?api={prefix}.Streaming
    &version=2&method=streaming
    &id=<unitID>
    &quality=original
    &_sid=<sid>
    &SynoToken=<token>
Cookie: id=<sid>
X-Syno-Token: <token>
```

- 只有 `item.isVideo` 才返回 URL。
- 流播放超时/失败后，回退到 7.2 的 `originalData`，下载原视频到临时文件后本地播放。
- AV 播放器只额外带 `User-Agent: MyPhotos/1.0 (macOS)`；认证通过 URL 里的 `_sid` 与
  `SynoToken` 完成。

### 7.4 EXIF 刷新

当前 UI 没有调用入口，但服务层实现了 `refreshEXIF(for:)`：如果条目的
`additional.exif` 已有值就直接返回，不发请求；否则发送：

```http
POST {root}/entry.cgi?api={prefix}.Browse.Item&version=1&method=get_exif
body: id=<itemID>&_sid=<sid>
```

`apiRawData` 发送时 version 只在 URL query（`version=1`），body 里没有 version；响应按
`data.exif` / `data.list[0].additional.exif` / 顶层 `exif` 的容错结构解析。

---

## 8. 界面功能和请求对应表

| 界面/功能 | 触发时发出的请求 |
|---|---|
| 登录 / OTP | `SYNO.API.Auth` v6 `login`（`/auth.cgi`），成功后 `SYNO.Foto.Browse.Item` v1 入口探测 |
| 自动重登 | 同上 `login`，随后重放触发 106/107/119/803 或 HTTP 401/403 的请求一次 |
| 退出登录/切换账号 | `SYNO.API.Auth` v6 `logout` |
| 启动/刷新 | Folder `list_parents`、Album `list`；然后 Favorites 列表、当前页面列表（人物只在点击“人物”时加载） |
| 所有照片 | `SYNO.FotoTeam.Browse.Item` v7 `list` |
| 照片/视频/实况筛选 | 同上 + `type=photo` / `video` / `live` |
| 点击“人物”菜单 | 先 `SYNO.FotoTeam.Browse.Person` v1 `count`（`show_more=true`、`show_hidden=false`），再 v1 `list`（`additional=["thumbnail"]`、`offset=0`、`limit=100`、`show_more=false`、`show_hidden=false`）；人物网格滚动到底自动继续 v1 `list`（同样的参数，`offset` 每次加 100，不重复 count）；人物卡片逐张请求 `GET /synofoto/api/v2/t/Thumbnail/get`（`id=personID`、`type="person"`、`cache_key`，无 `size`） |
| 点击人物 | `SYNO.FotoTeam.Browse.Item` v7 `list` + `person_id` |
| 展开文件夹 | `SYNO.FotoTeam.Browse.Folder` v2 `list` + `id=<父目录>` |
| 点击文件夹 | 并发 `Folder.list`（`id=<当前目录>`）+ `Team.Browse.Item.list`（`folder_id` / `sort_by=takentime` / `sort_direction=asc`，第一页 `limit=200`）；只展示直接子目录与本目录照片；滚动加载更多继续 offset 分页 |
| 最近添加 | `SYNO.FotoTeam.Browse.RecentlyAdded` v6 `list` |
| 搜索 | `SYNO.FotoTeam.Search.Search` v1 `list_item`，GET |
| 相册列表 | `SYNO.Foto.Browse.Album` v5 `list` |
| 点击相册 / 相册翻页 | `SYNO.Foto.Browse.Item` v7 `list` + `album_id` + 带引号的 `sort_by` / `sort_direction` |
| 添加到相册 | `SYNO.Foto.Browse.NormalAlbum` v1 `add_item`（4 种参数形状依次试） |
| 新建相册并添加 | `SYNO.Foto.Browse.NormalAlbum` v1 `create`（JSON 引号名字 + ID 数组） |
| 从相册移出 | `SYNO.Foto.Browse.NormalAlbum` v1 `delete_item`（3 种形状依次试） |
| 重命名相册 | `SYNO.Foto.Browse.Album` v1 `set_name`（先原样，失败后 JSON 引号名字） |
| 删除相册 | `SYNO.Foto.Browse.Album` v5 `delete` + `id=[...]` |
| 加载收藏 | `SYNO.FotoTeam.Browse.Item` v7 `list`：`favorite_only=true`，失败后试 `favorite=[true]` / `favorite=true` |
| 点击收藏页面 | `SYNO.FotoTeam.Browse.Item` v7 `list` + `favorite_only=true` |
| 收藏/取消收藏 | `SYNO.FotoTeam.Browse.Item` v7 `set_favorite`（103 时改 `set`），每张一条请求 |
| 删除照片/视频 | `{prefix}.Browse.Item` v7 `delete`，按空间分组，500 个 ID 一批 |
| 网格/信息面板/预取缩略图 | `GET /synofoto/api/v2/{t 或 p}/Thumbnail/get`，`id=unitID`，`type="unit"`，`size="m"` |
| 人物头像 | `GET /synofoto/api/v2/t/Thumbnail/get`，`id=personID`，`type="person"`，`cache_key`，不带 `size` |
| 查看器大预览 | 先 `/synofoto/api/v2/{t 或 p}/Thumbnail/get` + `size="xl"`，再 `Download` v2 `download` 原图；失败回退 `xl` 缩略图 |
| 导出 | `Download` v2 `download` 原图（每项一次；ZIP 会解包） |
| 播放视频 | `Streaming` v2 `streaming` URL；失败回退 `Download` v2 `download` |
| 手动刷新 | 重新发启动时的目录请求、收藏列表和当前范围列表 |
| 切换分组/缩放、打开信息面板、修改界面偏好、清缓存 | 纯本地，无 API 请求 |

---

## 9. 错误码和错误处理摘要

| 代码 | 含义 / 客户端处理 |
|---|---|
| `100` | 未知错误 |
| `101` | 参数错误；列表请求会用精简 additional 重试一次 |
| `102` | API 不存在（可能未安装 Synology Photos） |
| `103` | 操作不受支持；`set_favorite` / 文件夹根列表等有专门回退；文件夹根列表会改 `method=list&id=0` |
| `104` | API 版本不支持 |
| `105` | 无权限；人物列表、旧收藏等会按不支持处理 |
| `106` | 会话超时 → 自动重登并重试一次 |
| `107` | 会话被中断 → 自动重登并重试一次 |
| `119` | 会话失效 → 自动重登并重试一次 |
| HTTP `401` / `403` | 受保护请求的认证/授权失败 → 重登并重试一次；缩略图路由先走既有回退 |
| `803` | 共享空间文件夹无权限；NAS 重启后的旧会话也可能返回它 → 自动重登并重试一次，若仍 803 则提示权限不足 |
| `400` / `401` / `402` | 账号密码错误 / 账号停用类错误（登录接口） |
| `403` / `404` | 需要 OTP 或 OTP 无效（登录接口） |
| `407` | IP 被禁止访问 |
| `409` | 密码过期（错误文案已定义） |
| 其它 | 通用“NAS 返回错误（代码 N）” |

非 2xx HTTP 状态会转成 HTTP 错误；网络错误显示“无法连接 NAS”；会话重登失败需用户介入时
退回登录界面。

---

## 10. 当前 UI 未使用的服务层分支

这些请求在 `SynologyService` 里存在，但当前界面不会主动触发，仅供维护接口时参考：

- `.personal` 的时间线 / 文件夹 / 人物 / 媒体 / 最近添加：同一个接口加
  `SYNO.Foto` 前缀；App 只显示共享空间，不开放个人空间浏览。
- `.favorites(.personal)`：`SYNO.Foto.Favorite` v2 `list`（带 `additional`）；
  `favoriteIDs(space: .personal)` 用的是不带 `additional` 的版本 1 请求。
- `albumCover(for:)`：协议默认实现，取该相册第一张条目；当前界面没有调用。
- `refreshEXIF(for:)`：见 7.4 节，当前界面没有调用。
- 个人空间收藏切换仍走 `SYNO.Foto.Browse.Item` 的 `set_favorite` / `set`；
  App 的收藏操作只针对 `.team` 条目。

---

## 11. 源码索引

- `Sources/MyPhotosCore/API/SynologyService.swift`：所有真实网络请求、
  登录/重登、候选回退和会话错误处理。
- `Sources/MyPhotosCore/API/SynologyError.swift`：错误码文案和
  `canRetryAfterReauthentication` 判定。
- `Sources/MyPhotos/State/AppModel.swift`：功能触发、页面大小、文件夹单层加载、
  收藏/相册/删除/导出流程。
- `Sources/MyPhotosCore/Services/PhotoLibraryService.swift`：服务层接口约定。
- `Sources/MyPhotosCore/Services/ThumbnailStore.swift`：缩略图/原图缓存的请求入口。
- `Tests/MyPhotosCoreTests/SynologyServiceHTTPTests.swift`：请求 API、版本和参数的
  `URLProtocol` 回归测试。
