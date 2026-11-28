# 安徒生 · 影视聚合播放器

> mpv 内核（libmpv）+ Flutter 外壳的安卓影视播放器。
> 源来自 [wokaotianshi123/jgcj](https://github.com/wokaotianshi123/jgcj)（影视站之家采集源集合）。

## 功能

- **多源聚合搜索**：一次搜索并发查询最多 20 个采集源，按源分组展示结果
- **发现页**：选站浏览最新片单，支持分类筛选与分页加载
- **详情页**：多线路切换、剧集网格、继续观看
- **播放器**：libmpv（media_kit）解码，HLS/m3u8、倍速、选集、锁定、自动连播、进度记忆、屏幕常亮
- **片库**：观看历史（带进度条）、收藏
- **源管理**：41 个内置源（35 个实测可用）、逐个开关、一键全开/全关、支持导入 TVBox / LibreTV 配置地址

## 技术栈

| 层 | 选型 |
|---|---|
| UI | Flutter 3.27+ / Material 3（暗色影院风） |
| 播放内核 | `media_kit` 1.2.x（libmpv）、`media_kit_video`、`media_kit_libs_android_video` |
| 网络 | `dio`（容忍自签证书、UTF-8/Latin-1 兜底解码） |
| 解析 | 手写苹果CMS V10 协议，JSON / XML 双兼容 |
| 存储 | `shared_preferences`（历史、收藏、设置、源开关） |
| 图片 | `cached_network_image` |

## 目录

```
lib/
  main.dart              入口：初始化 media_kit、加载源与本地存储
  app.dart               底部导航骨架
  theme.dart             暗色主题
  core/
    models.dart          Site / VideoItem / PlayLine / Episode
    net.dart             Dio 客户端与文本解码
    cms_api.dart         苹果CMS协议：list / search / detail / play_url 解析
    sources.dart         内置源 + 远程配置 + 启停管理
    store.dart           历史 / 收藏 / 设置
  features/
    home/                发现页
    search/              聚合搜索
    detail/              详情与选集
    player/              libmpv 播放器
    library/             片库
    settings/            设置与源管理
  widgets/               海报卡、空态/错误态
assets/
  sources/sources.json   内置源清单（41 条）
  icon/                  应用图标（构建时由脚本写入 mipmap）
tools/
  patch_android.py       把 flutter create 模板改成项目配置
  make_icon.py           生成应用图标
  lint_brackets.py       Dart 括号配平自检
.github/workflows/build-apk.yml  自动构建 release APK
```

## 构建

### 方式 A：GitHub Actions（无需本地环境）

1. 把本目录推到 GitHub 仓库的 `main` 分支
2. Actions 自动运行 `build-apk`，产物在 Release 的 `v1.0.0` 标签下（`antusheng-arm64.apk`）
3. 也可在 Actions 页面手动 `Run workflow`

工作流会：安装 JDK 21 + Flutter stable → `flutter create` 生成 Android 骨架 → `tools/patch_android.py` 打配置 → `flutter build apk --release` → 发 Release + 上传 artifact。

### 方式 B：本地构建

```bash
# 需要 Flutter 3.27+、JDK 17+、Android SDK
flutter create --org com.wokaotianshi --project-name jgcjplayer --platforms=android .skel
cp -r .skel/android ./android && rm -rf .skel
python3 tools/patch_android.py
flutter pub get
flutter build apk --release --target-platform android-arm64
# 产物：build/app/outputs/flutter-apk/app-release.apk
```

> 生成的 `android/` 目录不入库（见 `.gitignore`），每次从官方模板重新生成，避免不同 Flutter 版本的 Gradle/AGP 配置漂移。

## 源管理

内置源清单在 `assets/sources/sources.json`，字段：

```json
{"key":"hhzyapi-com","name":"豪华","api":"https://hhzyapi.com/api.php/provide/vod/",
 "type":1,"searchable":true,"live":true,"origin":"zytvbox.json"}
```

- 只支持 `type=1` 的苹果CMS V10 采集接口（`?ac=list` / `?ac=videolist&wd=` / `?ac=videolist&ids=`）
- 需要 jar/spider 的源（TVBox java 规则）无法在纯 Dart 中执行，导入时会被过滤
- `live` 是内置清单生成时的实测结果，仅供参考；接口随时可能失效，可在设置里关掉
- 远程配置地址支持 TVBox / LibreTV 的 `sites` 列表，也支持本 App 的 `{"sites":[...]}` 格式

## 已知限制

- 苹果CMS 的 `vod_play_url` 大多是 m3u8 直链；若某源给的是网页地址，播放器会提示播不了（本 App 不做网页解析）
- 部分站有 WAF 限流，短时间多次请求会 403，隔一会儿再试
- 画中画、后台音频、投屏未实现（首版聚焦播放稳定性）
- release 包使用 debug 签名，仅用于侧载测试；上架应用商店请替换为自己的 keystore

## 免责声明

本 App 不提供、不存储任何影视资源，只聚合展示公开的采集接口。内容版权归各源站所有，请仅用于个人学习与测试，不要传播或商用。内置清单已排除成人/违规站点。
