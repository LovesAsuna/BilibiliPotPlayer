# BilibiliPotPlayer

适用于 PotPlayer 的 Bilibili 插件。如果配合[油猴脚本](https://greasyfork.org/zh-CN/scripts/461800-bilibilipotplayer)，可以直接在网页打开 PotPlayer 进行播放

## 安装插件

在 GitHub 仓库页选择 **Code → Download ZIP**，下载当前分支。

将项目 `Media/PlayParse` 路径下的 `MediaPlayParse - Bilibili.as`、`MediaPlayParse - Bilibili.ico` 和 `Bilibili_Config.json` 三个文件复制到 `{PotPlayer 安装路径}\Extension\Media\PlayParse` 文件夹下。

`MediaPlayParse - Bilibili.as` 提供了解析 `Bilibili` 链接的功能。

**直播弹幕、点播弹幕和对白字幕需要额外安装 [potplayer-live-danmaku](https://github.com/LovesAsuna/potplayer-live-danmaku#构建与安装)。** 按该仓库说明下载或自行构建 `BilibiliLiveDanmaku.exe`，将它放在 `MediaPlayParse - Bilibili.as` 同目录下，然后重启 PotPlayer。不安装辅助程序仍可播放音视频，但不会加载这些弹幕和字幕轨。`danmaku` 里的样式设置可选，不需要配置 `server`，也不使用远程转换服务。

将项目 `Media/UrlList` 路径下的 `MediaUrlList - Bilibili.as` 和 `MediaUrlList - Bilibili.ico` 两个文件复制到 `{PotPlayer 安装路径}\Extension\Media\UrlList` 文件夹下。

`MediaUrlList - Bilibili.as` 提供了列出 `Bilibili` 常用链接的功能，使用方式为按下 <kbd>ctrl</kbd> + <kbd>U</kbd> 并选择要播放的项目，如下图所示

![UrlList](https://cdn.jsdelivr.net/gh/chen310/BilibiliPotPlayer/public/urllist.png)

## 登录

先按下文扫码登录或手动填写 `Bilibili_Config.json`。打开 PotPlayer，按 <kbd>F5</kbd> 打开选项，点击`扩展功能`下的`媒体播放列表/项目`，再点击 `Bilibili`，然后打开`账户设置`，填写配置文件路径，如 `D:\DAUM\PotPlayer\Extension\Media\PlayParse\Bilibili_Config.json`。每次修改完配置文件，可能都要重启 PotPlayer 才能生效。

![Settings](https://cdn.jsdelivr.net/gh/chen310/BilibiliPotPlayer/public/settings.png)

点击测试按钮，如果弹出账号信息，就说明登录成功。

![Test](https://cdn.jsdelivr.net/gh/chen310/BilibiliPotPlayer/public/test.png)

### 扫码登录（Windows）

1. 从 **Actions → Build Windows cookie refresh helper** 的成功运行中下载 **Artifacts → BilibiliCookieRefresh-windows-amd64**，解压并将 `BilibiliCookieRefresh.exe` 放在 PotPlayer 的 `Extension\Media\PlayParse` 目录。它独立于弹幕辅助程序。
2. 双击 `BilibiliCookieRefresh.exe`。MyGo 原生窗口默认使用同目录的 `Bilibili_Config.json`。若 PotPlayer 使用其他路径，请点「选择配置」并选中同一文件。文件及其目录需要可写。
3. 用哔哩哔哩 App 扫码并在手机上确认。核对窗口中的 UID 和配置路径，点击「保存登录信息」，程序会将同一登录返回的 `cookie` 和 `refresh_token` 写入配置，保留注释和其他设置。重启 PotPlayer 后生效。

**若 B 站未签发刷新令牌**，程序不会自动覆盖配置。选择「仅保存 Cookie」会清空旧令牌、关闭自动续期；也可以重新扫码或直接关闭窗口保留原配置。二维码在本机生成，登录只请求 B 站接口。配置内的登录凭据是明文，请勿分享、上传或提交到仓库。

自行构建：用 Go 1.27.3 或更新版本在 `tools/cookie-refresh` 目录运行 `go build -trimpath -ldflags "-H windowsgui" -o BilibiliCookieRefresh.exe .`。

### 手动登录与自动续期

也可以[手动获取 Cookie](https://github.com/chen310/BilibiliPotPlayer/issues/62#issuecomment-1841909583)。可选的 `refresh_token` 来自同一次网页登录的 `www.bilibili.com` Local Storage 键 `ac_time_value`，留空则不自动续期。不能将旧令牌与另一份 Cookie 混用。

配置两项后，插件调用同一程序静默检查续期，不弹窗、不常驻。只有 B 站要求续期才更新这两项，写入成功后才确认续期。旧 Cookie 随后可能失效，包括使用同一份登录信息的其他客户端。登录失效时可以重新扫码。

接口参考：[Web 扫码登录](https://sessionhu.github.io/bilibili-API-collect/docs/login/login_action/QR.html)（社区整理）。

## 使用方法

### 播放视频/直播

将 Bilibili 链接拖到 PotPlayer，或者按 <kbd>ctrl</kbd> + <kbd>U</kbd> 粘贴 Bilibili 链接即可播放。可参考[视频](https://www.bilibili.com/video/BV1mM41177kT)

如果 PotPlayer 切换直播画质时又回到默认档，可在直播间链接末尾加 `?qn=250`（720P 超清）或 `?qn=10000`（原画）再打开。此方式只播放指定档位；B 站未返回该档位时不会自动降档。

### 弹幕与对白字幕

安装辅助程序后，普通视频按 <kbd>L</kbd> 切换弹幕和 B 站提供的对白字幕轨。打开直播间时，实时弹幕会直接显示在画面上。

在 `Bilibili_Config.json` 的 `danmaku` 中调整直播和点播弹幕的样式：

- `stayTime`：滚动弹幕横穿画面的秒数，默认 `15`（可设 `4`–`30`），越小越快。
- `displayArea`：用于分配弹幕行的画面高度比例，默认 `0.8`（可设 `0.1`–`0.95`）。例如 `0.3333` 约为画面上方三分之一；点播底部固定弹幕仍从底部开始排列。
- `font`、`fontSize`、`opacity`：字体、字号和不透明度。`font` 留空使用默认字体。

不配置 `danmaku` 时使用默认值。将 `enable` 设为 `false` 会停用辅助程序加载的直播弹幕、点播弹幕和对白字幕。修改配置后重启 PotPlayer。

### 搜索

按 <kbd>ctrl</kbd> + <kbd>U</kbd>，在文件地址列表中选择`搜索`，然后到上面的输入框中替换关键词，最后回车即可

![Search](https://cdn.jsdelivr.net/gh/chen310/BilibiliPotPlayer/public/search.png)

### 跳过片头片尾

对于一些电视剧、番剧，能够跳过片头和片尾。具体设置为：在 PotPlayer 上点击鼠标右键，选择`播放`-`跳略播放`-`跳略播放设置`

![Skip_Settings](https://cdn.jsdelivr.net/gh/chen310/BilibiliPotPlayer/public/skip_1.png)

勾选`跳略播放`和`章节名称`，并在名称列表中追加`哔哩哔哩-片头`和`哔哩哔哩-片尾`两项，每一项之间用英文分号`;`隔开。

![Skip_Settings](https://cdn.jsdelivr.net/gh/chen310/BilibiliPotPlayer/public/skip_2.png)

### 在列表中显示缩略图

按 <kbd>F6</kbd> 打开播放列表，点击鼠标右键，点击`样式`，选择`显示缩略图`，即可显示视频的缩略图。

![Thumbnail](https://cdn.jsdelivr.net/gh/chen310/BilibiliPotPlayer/public/thumbnail.png)

### 创建自动更新的播放列表

按 <kbd>F6</kbd> 打开播放列表，点击新建专辑，起一个合适的专辑名称，选择外部播放列表，并填写相应的链接，再点击确定即可。这样就得到一个可以自动更新的列表。

![Create_Playlist](https://cdn.jsdelivr.net/gh/chen310/BilibiliPotPlayer/public/create_playlist_1.png)

![Create_Playlist](https://cdn.jsdelivr.net/gh/chen310/BilibiliPotPlayer/public/create_playlist_2.png)
