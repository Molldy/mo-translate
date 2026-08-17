# MoTranslate (MoTranslate-next) — 使用说明

MoTranslate 是基于 BabelDOC 的 PDF 翻译工具，提供两种形态：

- **桌面版 `MoTranslate.exe`**：PyWebView 内嵌窗口（Edge WebView2），无需浏览器，双击即用；
- **CLI 版 `pdf2zh.exe`**：命令行翻译，或 `--gui` 打开浏览器界面。

---

## 一、打包（Build）

打包产物是一个**便携目录**（PyStand 结构，内含内嵌 Python 与全部依赖），
不需要安装器，拷贝即可运行。

### 方式 A：GitHub Actions（推荐，官方流程）

1. 打开仓库 → **Actions** → 左侧 **windows exe Release Workflow**；
2. 点击 **Run workflow**，填写 `release_version`（例如 `v2.8.2`）；
3. 等待两个 job 完成：
   - `build-win64-exe`：构建并上传产物；
   - `test-win64-exe`：自动验证 CLI 翻译、离线资产回退、桌面应用冒烟测试；
4. 在 job 的 **Artifacts** 中下载 `win64-exe`，解压即得完整程序目录。

### 方式 B：本地一键脚本（Windows）

前置条件：安装 [uv](https://docs.astral.sh/uv/)（`winget install astral-sh.uv`）、可联网（GitHub / PyPI）。

```powershell
# 全量打包（含 babeldoc 离线模型包，首次会联网下载约 400MB 模型缓存）
.\script\build_desktop.ps1

# 仅跳过离线资产包（体积更小、更快）
.\script\build_desktop.ps1 -SkipOfflineAssets

# 指定输出目录
.\script\build_desktop.ps1 -OutputDir dist
```

脚本步骤（与 CI 一致）：

> 下载做了健壮性处理：每个 zip 都校验有效性（文件头 + 大小），无效自动换源；
> Python 内嵌包源依次为 python.org → 华为云镜像 → npmmirror；GitHub 资源失败时经 ghfast.top 代理重试。

1. 下载内嵌 Python（`python-3.13.3-embed-amd64.zip`）→ `runtime/`；
2. 下载 [PyStand](https://github.com/skywind3000/PyStand) → 生成 `pdf2zh.exe`（CLI 变体）与 `MoTranslate.exe`（GUI 变体）；
3. `uv venv` + 安装项目依赖与 `pywebview` → 复制 `site-packages/`；
4. 复制引导脚本 `_pystand_static.int` 与图标；
5. `babeldoc --generate-offline-assets` 生成 `offline_assets_*.zip`（模型/字体/CMap，约 217MB）；
6. `rcedit` 为 exe 写入图标（`icon.ico`）与版本信息。

> 图标生成：`python script/generate_icon.py`（Pillow 绘制，输出 `pdf2zh_next/assets/icon.ico` 与 `icon.png`，改设计后重跑即可）。

### 产物结构

```
build/  （即最终发布目录）
├── MoTranslate.exe   桌面版（双击启动，无控制台）
├── pdf2zh.exe             CLI / 浏览器模式
├── _pystand_static.int    PyStand 引导脚本（按 exe 名分流）
├── icon.ico / icon.png    应用图标
├── runtime/               内嵌 Python（约 40MB）
├── site-packages/         全部 Python 依赖
└── offline_assets_*.zip   babeldoc 离线资产（版面分析 ONNX、OCR、字体、CMap）
```

---

## 二、安装（Install）

### 便携安装（推荐）

1. 将整个 `build/` 文件夹**拷贝/解压到任意位置**（例如 `D:\Apps\MoTranslate`）；
   ⚠️ 不要只拷贝 `MoTranslate.exe`，必须保留 `runtime/`、`site-packages/`、`_pystand_static.int`；
2. **双击 `MoTranslate.exe`** 启动桌面应用；
3. （可选）右键 `MoTranslate.exe` → **发送到** → **桌面快捷方式**。

### 首次启动

- 自动将 `offline_assets_*.zip` 解压到 `%USERPROFILE%\.cache\babeldoc`（约 1 分钟），
  此后版面分析 / OCR / 字体 / CMap 全部本地可用，无需联网下载；
- 配置保存在 `%USERPROFILE%\.config\pdf2zh\`（`config.v3.toml`），默认界面语言为简体中文；
- 翻译输出默认在 `%LOCALAPPDATA%\MoTranslate-next\work\pdf2zh_files\` 下；
- 日志写入 `%LOCALAPPDATA%\MoTranslate-next\desktop.log`（启动失败时也会弹窗提示并记录堆栈）。

### 系统要求

- **Windows 10 / 11 x64**；
- **WebView2 Runtime**：Windows 11 内置；Windows 10 一般随 Edge 预装，
  缺失时请安装 [Evergreen WebView2 Runtime](https://developer.microsoft.com/microsoft-edge/webview2/)；
- .NET Framework 4.6.2+（系统自带，无需处理）；
- 翻译需要联网（默认 SiliconFlow 免费引擎；离线包仅覆盖本地模型/字体，
  LLM 翻译 API 仍须联网，可切换 Ollama / Xinference 使用本地模型实现完全离线）。

### 卸载

直接删除程序文件夹即可，无注册表残留。如需清除数据：

```
%USERPROFILE%\.cache\babeldoc          # 模型缓存
%USERPROFILE%\.config\pdf2zh\          # 配置
%LOCALAPPDATA%\MoTranslate-next\  # 输出与日志
```

---

## 三、日常使用（简述）

- **桌面版**：上传 PDF → 选择语言与服务 → 点「翻译」→ 预览区实时查看 → 下载 mono/dual/glossary/zip；
- **CLI 版**：

  ```powershell
  pdf2zh.exe input.pdf -o output_dir
  pdf2zh.exe --gui                 # 打开浏览器界面
  pdf2zh.exe --help                # 全部参数
  ```

- **开发模式**（无需打包）：`python -m pdf2zh_next.desktop` 直接以窗口运行。

---

## 四、常见问题

| 问题               | 处理                                                                             |
| ------------------ | -------------------------------------------------------------------------------- |
| 双击无反应         | 查看 `%LOCALAPPDATA%\MoTranslate-next\desktop.log`；确认 WebView2 Runtime 已安装 |
| 首次启动很慢       | 正在解压离线资产包（约 1 分钟），属正常                                          |
| 离线包与版本不匹配 | 引导脚本会忽略不匹配的旧包并继续（需联网兜底），重新打包即可                     |
| 想完全离线翻译     | 安装 Ollama / Xinference 并在应用内选择对应引擎                                  |
