<h1 align=center>Aether</h1>

<p align=center><a href="README.md">English</a> | 简体中文</p>

<div align=center>

Aether 是一个 Quickshell 桌面 shell，在 upstream **Caelestia** 之上合并了
**MiDnight Shell** 与 **OP-Caelestia**。一个 shell、一份配置、一个 CLI —— 通过开关启用功能，
而不是同时维护多个 fork。
</div>

<p align=center>
<a href="#installation">安装</a> ·
<a href="hypr/README.md">Hyprland 配置</a> ·
<a href="docs/README.md">文档</a> ·
<a href="docs/architecture.md">架构</a>
</p>

> [!NOTE]
> 这是三个 GPL-3.0 项目的合并：[caelestia-dots/shell](https://github.com/caelestia-dots/shell)
> （upstream）、[dim-ghub/midnight-shell](https://github.com/dim-ghub/midnight-shell)（基线）以及
> [OVERxPOWERED/op-caelestia-shell](https://github.com/OVERxPOWERED/op-caelestia-shell)。
> 参见[致谢](#credits)与 `docs/provenance.md`。

## Aether 套件

Aether Shell 就是本仓库。另外两个可选配套项目位于各自的仓库：

| 项目 | 是什么 | 安装 / 管理方式 |
|---|---|---|
| **Aether Shell**（本仓库） | Quickshell 桌面 shell；仓库内的 `aether` CLI（配色、壁纸、截图、录屏、Hyprland 配置、Firefox native-messaging host、setup 与 doctor）；`hypr/` 中的 Hyprland 配置；Qt 平台主题；Doctor 检查 | AUR `aether-shell-git`，或按下文从源码构建 |
| **[aether-sddm](https://github.com/clague/aether-sddm)** | 独立的 SDDM 登录主题，跟随 Aether 的配色、壁纸和头像 | 可选；优先安装 AUR `aether-sddm-git`，然后运行 `aether sddm setup`（手动后备：`aether sddm install`） |
| **[aetherfox](https://github.com/clague/aetherfox)** | 独立的 Firefox UI 主题（userChrome/userContent 与 fx-autoconfig） | 可选；`aether aetherfox install` / `aether aetherfox uninstall` |

推荐安装顺序：

1. 安装 Aether Shell，然后运行 `aether setup`（或依次运行 `aether hypr install` 和
   `aether doctor`）来链接 Hyprland 配置并检查桌面状态。
2. 可选：安装 `aether-sddm-git` 并运行 `aether sddm setup`，选择登录主题并同步配色、壁纸和
   头像到 SDDM。（`aether sddm install` 是手动后备；建议优先使用包管理器。）
3. 可选：运行 `aether aetherfox install`，把 aetherfox 主题安装到 Firefox profile。

两个配套项目都是可选的，且彼此独立。`aether browser install`（供 Firefox/Zen 扩展使用的
native-messaging host）与 aetherfox 是两件事。`aether setup` 会引导 Hyprland、aetherfox 和 SDDM
步骤；`aether doctor` 则报告之后缺失或不健康的项目。

<a id="features"></a>

## 功能

大多数导入的功能在未使用时没有成本，因此始终可用且没有开关：启动器中的剪贴板历史、emoji
搜索、窗口切换与按键查看器；Wallhaven；桌面歌词；主题包；番茄钟与草稿本；锁屏关机确认；
通知栏中的 Dino 游戏；以及 MiDnight 的 Dock 和 Shimeji（它们在自己的设置页上保留单独的
**Enabled** 开关）。

只有启用后才产生成本的功能保留 `aether.features` 开关。每个开关都在使用它的 Nexus 页面上：

| 标志 | 默认值 | 开关位置 |
|---|---|---|
| `overview` | 开启 | Panels → Taskview |
| `videoWallpaper` | 开启 | Wallpaper & style |
| `badApple` | 关闭 | Panels → Utilities |
| `hotspot` | 开启 | Network |
| `btAgent` | 开启 | Connected devices |

有三个组件在两个 fork 中都真实存在 —— 音频弹出层、工作区概览和 Dock。它们位于
`aether.variants` 而不是 `aether.features`，因为这里选择的是*哪种实现*，而不是是否启用；
它们的选择器分别在 Audio、Taskview 和 Dock 页面。第四个组件锁屏中心也是真正的双实现，但它的
OP 版本依赖本项目拒绝的图案锁（D10），因此在解决前没有对应键名。

这里没有预设层：每个默认值都是静态的，只有对应页面上的开关才能修改。

### Qt 应用跟随 shell

`plugin/src/Aether/QtTheme/` 会构建一个 Qt 平台主题，让 Qt Widgets 应用使用 shell 当前显示的
配色，而不是 KDE 或 `qtengine` 提供的另一套调色板。它读取
`~/.local/state/aether/scheme.json`，并在应用运行时重新应用，因此切换配色无需重启即可生效。

它是可选的。系统安装会放到 `${prefix}/lib/qt6/plugins/platformthemes`；对于源码 checkout，
运行 `./tools/install-qt-theme.sh`，然后在 `~/.config/aether/hypr-user.lua`（不是共享的
Hyprland 配置）中设置两个环境变量：

```sh
hl.env("QT_QPA_PLATFORMTHEME", "aether")
hl.env("QT_PLUGIN_PATH", (os.getenv("HOME") or "") .. "/.local/lib/qt6/plugins")
```

它是插件，因此会随 shell 一起重建，并在 Qt 升级后必须重新构建 ——
`install-qt-theme.sh` 会重新复制新的构建结果，系统安装则由包管理器重新安装。
参见 `docs/architecture.md` 中的 D12。

#### Kvantum

如果安装了 Kvantum 并且用 `kvantummanager` 选择了主题，引擎会把它选为控件样式。Kvantum 从自己的
主题文件绘制，并在 `polish()` 期间替换应用调色板，所以**激活时它的颜色优先** —— 这是有意为之：
强行把 Aether 调色板覆盖回去，会让 Kvantum 的背景配上属于另一主题的文字，比两者任一种都更糟。

Qt Quick 应用不会创建 `QStyle`，会保留 Aether 调色板，因此无论哪种情况，shell 及其界面都跟随
配色方案。

控件样式是一个设置项，而不是环境变量：**Look & feel → Qt applications → Widget style**，
保存在 `~/.config/aether/shell.json` 的 `qt.style` 中。列表包含 Qt 在当前机器上能创建的所有
样式，以及 **Automatic**。

解析顺序：

1. `QT_STYLE_OVERRIDE`（如果设置）—— Qt 会在任何平台主题之后应用它，调色板归属跟随实际加载
   的样式。
2. `qt.style`，当其指向已安装的样式时。
3. Kvantum，当 `~/.config/Kvantum/kvantum.kvconfig` 指定的主题可以解析时。
4. CLI 的 `~/.config/qtengine/config.json` 中的样式，当该样式已安装时。
5. Fusion，即 Qt 的默认行为。

如果一个值指向本机没有的样式，它会保留该值并回退到自动选择，因此临时卸载某个样式一下午不会
改写设置。该设置不能放在 CLI 的配置文件中：该文件会在每次配色变化时由模板重新生成，写在那里
的选择只能存活到下一次配色变化。

<a id="installation"></a>

## 安装

AUR 上的软件包是 [`aether-shell-git`](https://aur.archlinux.org/packages/aether-shell-git)：

```sh
yay -S aether-shell-git          # or paru, or your AUR helper of choice
```

它会把 shell 安装到 `/etc/xdg/quickshell/aether`，把 `aether` 命令（以及 `aether-askpass`）
安装到 `/usr/bin`，并把 Hyprland 参考配置放到 `/usr/share/aether-shell/hypr`。所有内容都位于
`aether` 路径下，因此可以与 `caelestia-shell-git` 共存。

shell 只是安装的一半，另一半是 Hyprland 配置，用一条命令即可安装：

```sh
aether hypr install
```

它会把软件包里的配置链接到 `~/.config/hypr`，并把原有内容移动到
`~/.config/hypr.aether-backup.<timestamp>`。安装和备份前都会要求确认；`-y` / `--yes` 可在脚本中
跳过提示。之后要恢复原配置，运行：

```sh
aether hypr restore [BACKUP]
```

省略 `BACKUP` 时，`aether hypr restore` 使用最新的 `~/.config/hypr.aether-backup.*`。除非传入
`-y` / `--yes`，否则修改前会询问；它通过暂存副本恢复备份，并在成功后删除被恢复的备份。如果当前
`~/.config/hypr` 含有不是 Aether 创建的文件，它会被移动到
`~/.config/hypr.aether-replaced.<timestamp>` 而不是删除；如果其中只有 Aether 的符号链接，则只移除
这些链接。**在使用 Nexus → Hyprland 之前请先安装：**那些页面会写入
`~/.config/aether/hypr-vars.lua`，只有这份配置会读取它。不安装的话，页面保存的设置永远不会到达
Hyprland，页面也会给出提示。

`aether setup` 会引导你完成 Hyprland 配置、可选的 aetherfox 和可选的 SDDM 步骤（见
[Setup、Doctor 与 Hyprland 恢复](#setup-doctor-and-hyprland-restore)）。

你自己的调整放在 `~/.config/aether/hypr-user.lua`，它最后加载，也由
**Nexus → Hyprland → User configuration** 编辑。把仍需要的内容从备份中移到这里，然后用
`aether hypr restore` 移除备份。[`hypr/README.md`](hypr/README.md) 说明了布局以及设置页写入的
变量。

<a id="from-source"></a>

### 从源码安装

<details><summary id="dependencies">依赖</summary>

-   `python-materialyoucolor` 和 `python-pillow` —— 仓库内的命令入口（`bin/aether`）用它们生成
    动态调色板和壁纸缩略图。不需要 `caelestia` 二进制；这个 shell 使用的子命令都位于 checkout
    中。
-   `fuzzel` 和 `cliphist` —— 仅用于删除单条剪贴板记录。搜索和复制历史是启动器自己的视图。
-   [`quickshell-git`](https://quickshell.outfoxxed.me) - 必须是 git 版本，而不是最新的 tag 版本
-   [`hyprmoncfg`](https://github.com/crmne/hyprmoncfg) —— 可选；Display 页面用它保存和应用显示器
    布局。没有它时，实时布局更改仍然有效，但不会被持久化，已保存的 profile 也不可用。
-   [`swappy`](https://github.com/jtheoof/swappy) —— 可选；当 `aether screenshot` 在 shell 会话外
    运行时作为备用编辑器。
-   [`tesseract`](https://github.com/tesseract-ocr/tesseract) 和某个 `tesseract-data-*` 包 —— 可选；
    截图编辑器中的文字识别。
-   [`wl-clipboard`](https://github.com/bugaevc/wl-clipboard) —— `wl-copy`，用于仅复制到剪贴板的
    截图
-   [`ddcutil`](https://github.com/rockowitz/ddcutil)
-   [`brightnessctl`](https://github.com/Hummer12007/brightnessctl)
-   [`app2unit`](https://github.com/Vladimir-csp/app2unit)
-   [`libcava`](https://github.com/LukashonakV/cava)
-   [`networkmanager`](https://gitlab.freedesktop.org/NetworkManager/NetworkManager)
-   [`lm_sensors`](https://github.com/lm-sensors/lm-sensors)
-   [`aubio`](https://github.com/aubio/aubio)
-   [`libpipewire`](https://github.com/PipeWire/pipewire)
-   [`libqalculate`](https://github.com/Qalculate/libqalculate)
-   [`power-profiles-daemon`](https://gitlab.freedesktop.org/upower/power-profiles-daemon)
-   [`protobuf`](https://github.com/protocolbuffers/protobuf) 和
    [`openssl`](https://github.com/openssl/openssl) —— 用于 Quick Share
-   输入法，如果你需要输入多种文字 —— `fcitx5`（配合 `fcitx5-qt`）或
    `ibus`，**并且在合成器环境中设置 `QT_IM_MODULE`**（Hyprland 配置中的
    `env = QT_IM_MODULE,fcitx`，或 Lua 配置中的 `hl.env("QT_IM_MODULE", "fcitx")`）。Hyprland
    不会把 text-input-v3 转发给 layer surface，因此输入法必须通过 Qt 自己的插件，
    并且该变量在 shell 启动前就会被读取。参见 trap T66。
-   [`ttf-material-symbols-variable`](https://github.com/google/material-design-icons)
-   [`ttf-rubik-vf`](https://github.com/googlefonts/rubik)
-   [`ttf-cascadia-code-nerd`](https://github.com/ryanoasis/nerd-fonts)
-   `qt6-base`
-   `qt6-declarative`

构建依赖：

-   [`cmake`](https://gitlab.kitware.com/cmake/cmake)
-   [`ninja`](https://github.com/ninja-build/ninja)
</details>

> [!IMPORTANT]
> 下面的命令（以及“更新”章节中的命令）假设 `$XDG_CONFIG_HOME` 已设置。
> 如果未设置，请将其替换为你的配置目录路径（通常是 `~/.config`）。

克隆到 `$XDG_CONFIG_HOME/quickshell/aether`，然后用 `cmake` 构建并安装：
```sh
cd $XDG_CONFIG_HOME/quickshell
git clone <this repository> aether

cd aether
cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/
cmake --build build
sudo cmake --install build

# Put the command surface on PATH: Hyprland can only call a name.
./tools/install-cli.sh
```

`~/.local/bin` 必须在 Hyprland 启动前位于会话的 `PATH` 中：`execs.lua` 会用 `aether` 启动 shell，
按键绑定也使用同一个名字。

> [!NOTE]
> `VERSION` 和 `GIT_REVISION` 来自本地 checkout —— 最近的 tag 和 `HEAD`。
> 没有 `.git` 的源码树会回退到通过网络查询上游仓库。如有需要，可用
> `-DVERSION=` / `-DGIT_REVISION=` 覆盖。

> [!TIP]
> 可以通过 CMake 标志 `INSTALL_LIBDIR`、`INSTALL_QMLDIR` 和 `INSTALL_QSCONFDIR`
> 分别自定义库（例如版本 helper）、QML 插件和 Quickshell 配置目录的安装路径。
> 如果设置了 `INSTALL_LIBDIR`，系统环境中的 `AETHER_LIB_DIR` 也必须设置为同一目录。
>
> 例如，安装到 `~/.config/quickshell/aether` 以便本地修改：
>
> ```sh
> mkdir -p ~/.config/quickshell/aether
> cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/ -DINSTALL_QSCONFDIR="$HOME/.config/quickshell/aether"
> cmake --build build
> sudo cmake --install build
> sudo chown -R $USER ~/.config/quickshell/aether
> ```

### Nix

> [!WARNING]
> 对 NixOS 的支持有限/没有支持。风险自负。

flake 继承自 upstream 并且可以构建，但它不是完整的 NixOS 模块，也不代表支持 NixOS。可以从
GitHub 或本地 checkout 运行：

```sh
nix run github:clague/aether-shell
# or, from a local checkout
nix run /path/to/this/repo
```

包暴露为 `packages.<system>.default`，包含仓库内的命令入口（`bin/aether`）；没有单独的 CLI 包。
另有一个 Home Manager 模块可用（见 [Home Manager 模块](#home-manager-module)）。

要刷新锁定的输入，请在 checkout 中运行 `nix flake update`，并提交更新后的 `flake.lock` 以固定结果。
本 fork 不启用 upstream 的每周 flake 输入更新 bot，因为它依赖 upstream 专用的应用凭据。

### 开发

```sh
./tools/dev-shell.sh          # isolated config and state; never touches a live session
./tools/verify.sh             # every CI gate in one run, prints GREEN or RED
```

项目自有代码位于 `bin/`、`cli/`、`docs/`、`hypr/`、`packaging/`、`tests/` 和 `tools/`；
其余内容保持 upstream 的目录形状并尽量贴近其 upstream 路径，以便 merge 成本低。
[`docs/README.md`](docs/README.md) 有完整划分，[`docs/architecture.md`](docs/architecture.md)
记录决策，[`docs/traps.md`](docs/traps.md) 记录雷区。

## 组件

-   控件工具包：[`Quickshell`](https://quickshell.outfoxxed.me)
-   窗口管理器：[`Hyprland`](https://hyprland.org)
-   Shell 代码：upstream [`caelestia-dots/shell`](https://github.com/caelestia-dots/shell)，以
    [MiDnight Shell](https://github.com/dim-ghub/midnight-shell) 为基线，并在上面挑选
    [OP-Caelestia](https://github.com/OVERxPOWERED/op-caelestia-shell) 的提交
-   Hyprland 侧配置：本仓库中的 [`hypr/`](hypr/README.md)，不是单独的 dotfiles 仓库

## 全局快捷键

所有按键绑定都可以通过 Hyprland
[global shortcuts](https://wiki.hypr.land/Configuring/Basics/Binds#dbus-global-shortcuts) 访问。

### 可用快捷键

| 快捷键名称 | 说明 |
|---------------|-------------|
| `aether:controlCenter` | 打开控制中心 |
| `aether:launcher` | 开关启动器 |
| `aether:dashboard` | 开关仪表板 |
| `aether:session` | 开关会话菜单 |
| `aether:sidebar` | 开关侧边栏 |
| `aether:utilities` | 开关工具面板 |
| `aether:emoji` | 打开 emoji 选择器 |
| `aether:clipboard` | 打开剪贴板历史 |
| `aether:windowSwitcher` | 打开窗口切换器 |
| `aether:keybinds` | 打开按键绑定列表 |
| `aether:wallpaper` | 打开壁纸选择器 |
| `aether:showall` | 开关所有 UI 元素 |
| `aether:terminal` | 开关终端抽屉 |
| `aether:screenshot` | 点击窗口获取其画面，或拖动选择区域 |
| `aether:screenshotFreeze` | 在冻结画面上点击窗口或拖动选择区域 |
| `aether:screenshotClip` | 点击窗口或拖动选择区域；仅复制 |
| `aether:screenshotFreezeClip` | 在冻结画面上点击窗口或拖动；仅复制 |
| `aether:screenshotWindow` | 同一个选择器的别名 |

### Hyprland 按键绑定示例

要在 Hyprland 中绑定这些快捷键，请在配置中添加：

```conf
# Launcher and UI elements
bind = SUPER, SPACE, global, aether:launcher
bind = SUPER, RETURN, global, aether:launcher
bind = SUPER, S, global, aether:controlCenter

# Added by the forks
bind = SUPER, E, global, aether:emoji
bind = SUPER, V, global, aether:clipboard
bind = SUPER, W, global, aether:windowSwitcher
bind = SUPER, K, global, aether:keybinds
bind = SUPER, B, global, aether:wallpaper
bind = SUPER, T, global, aether:terminal

# Other toggles
bind = SUPER, D, global, aether:dashboard
bind = SUPER, N, global, aether:sidebar
bind = SUPER, M, global, aether:utilities
```

### 截图

- `aether screenshot` 截取当前聚焦的显示器，复制到剪贴板并缓存；通知中可以 **Open** 在编辑器
  打开，或 **Save** 保存到 `~/Pictures/Screenshots`。
- `aether screenshot -r` 打开实时选择器：**点击窗口**获取其原始表面，或**拖动框选**普通合成
  区域。两者都会打开编辑器。`-r -f` 在冻结画面上做同样的事；`-r "x,y wxh"` 跳过选择器，直接
  使用固定几何。
- `aether screenshot -w` 跳过选择器并直接截取聚焦窗口；`-w <stableId>` 截取
  `hyprctl clients -j` 中的指定窗口。两者都会打开编辑器（和拖动区域一样），并使用 `grim -T`，
  因此文件是窗口自己的 RGBA 表面：没有壁纸、模糊、圆角或其他窗口。`--clipboard` 会复制带边框的
  结果，而不是打开编辑器。
- 编辑器以原生分辨率显示截图，并以该分辨率导出。它支持裁剪、矩形、箭头、画笔、文字和马赛克，
  撤销/重做、复制和保存。OCR 按钮会用本地 `tesseract`、AI 助手当前启用的视觉模型或 OCR.space
  识别当前图片；文字可以复制，或通过 Google（默认，无需密钥）、DeepL 或 LibreTranslate 翻译。
  OCR 和翻译设置在 **Nexus → Desktop → Screenshots**。
- 窗口截图在到达编辑器或剪贴板之前会渲染成 macOS 风格：透明内边距、圆角、边框和阴影。数值
  跟随运行中的 Hyprland 配置：`decoration:rounding`、`general:border_size`、
  `general:col.active_border`、`decoration:shadow:range`、`decoration:shadow:render_power`、
  `decoration:shadow:scale`、`decoration:shadow:offset` 和 `decoration:shadow:color`。
  内边距跟随阴影范围。
  阴影复现合成器自身的衰减公式，`alpha = A * (1 - d/range) ** render_power`，并结合 Hyprland
  对阴影颜色的线性光预乘（因此低 alpha 的配色阴影在 PNG 中仍像屏幕上一样可见）；offset 会在其
  方向拉伸衰减，而不是在窗口下平移一块实心色块。
  当无法查询 Hyprland 时（测试、会话外的脚本），使用内置默认值。边框渲染为**透明**，因此可以
  叠到任意背景上，阴影保存在 alpha 通道中。**Nexus → Desktop → Screenshots** 控制这些：*Follow
  the window manager* 默认开启；关闭后会显示圆角、边框宽度/颜色、阴影开关/范围/强度/偏移/
  颜色。CLI 读取 `shell.json` 中相同的 `aether.windowFrame` 配置块。区域和全屏截图不加边框。

  Hyprland 没有 API 可以把窗口*连同其服务端装饰*渲染到 alpha 缓冲区：toplevel 导出明确不包含
  装饰，而工作区/输出截图会包含桌面背景。上面的边框是根据 Hyprland 暴露的值重建的。颜色支持
  `rgba(RRGGBBAA)`、`rgba(r, g, b, a)` 和 `#RRGGBB[AA]`。
- `aether:screenshotWindow` 是选择器的别名，用于兼容现有绑定。
- `aether:screenshotClip` 和 `aether:screenshotFreezeClip` 使用同一个选择器，但会复制而不是
  打开编辑器；点击窗口复制原始表面，拖动则复制区域。它们没有默认绑定。

### Firefox / Zen 扩展

- `aether browser install` 会安装跟随 Caelestia 的 Firefox/Zen 扩展所需的 native-messaging
  host：CaelestiaFox 和 Caelestia Startpage 使用 `caelestiafox` host，caelestia-tab 使用
  `caelestia_tab`。host 读取 `~/.local/state/aether/scheme.json` 和当前壁纸，因此工具栏主题、
  起始页和新标签页背景会实时跟随 Aether —— 不需要安装 Caelestia，也不需要复制
  `~/.local/state/caelestia`。
- manifest 写入 `~/.mozilla/native-messaging-hosts` 和
  `~/.config/mozilla/native-messaging-hosts`（当 `~/.zen` 存在时还会写入
  `~/.zen/native-messaging-hosts`）。已存在的 manifest 会保存一次为
  `<name>.json.aether.bak`。安装后请重启 Firefox 或 Zen。
- caelestia-tab 的媒体、GitHub 和歌词小组件不由 host 提供；配色、壁纸和设置仍会同步。

### aetherfox

- `aether aetherfox install` 会把独立的
  [aetherfox](https://github.com/clague/aetherfox) Firefox UI 主题安装到 Firefox profile。它会
  下载固定提交的归档，或用 `--source DIR` 读取本地 checkout；`--profile PATH` 指定
  profile，否则使用 `FIREFOX_PROFILE` 或 `profiles.ini`。
- 它会替换 `user.js`、`chrome/` 中的文件以及 `/usr/lib/firefox` 下的系统 fx-autoconfig 文件，
  并事先警告并列出每个将被覆盖的现有文件。原文件保存在
  `~/.local/state/aether/aetherfox/backups`，由 `aether aetherfox uninstall` 恢复。两个命令都会
  请求确认，除非传入 `-y` / `--yes`；写入系统文件时可能会调用 `sudo`。完成后重启 Firefox。

### aether-sddm

- 配套登录界面是独立的 [aether-sddm](https://github.com/clague/aether-sddm) 仓库。**建议优先使用
  包管理器**：安装 AUR 包 `aether-sddm-git`，然后用 `aether sddm setup`（包内也提供
  `aether-sddm-setup`）配置。手动安装不会被包管理器跟踪、更新或卸载。
- `aether sddm setup` 会选择已安装的主题、写入 `/etc/sddm.conf.d/zz-aether.conf`，把
  `~/.config/aether/cli.json` 中的 `theme.postHook` 和 `wallpaper.postHook` 指向该主题，并执行
  首次同步。它优先使用已安装的 `aether-sddm-setup`，或用 `--source DIR` 指定本地 checkout；
  两者都没有时会下载固定版本的 aether-sddm 归档。如果你改为在 KDE 的 Login Screen (SDDM)
  设置中选择 **Aether SDDM**，请运行 `aether sddm setup --no-sddm-config`，只配置 postHook 并
  同步。只要 `zz-aether.conf` 存在，它的优先级就高于 KDE 的登录屏幕配置。除非传入
  `-y` / `--yes`，否则修改前会先确认。
- `aether sddm install` 是不使用软件包时的手动后备方式。它会警告优先使用包管理器，下载固定
  版本的 aether-sddm 归档（或用 `--source DIR` 指定本地 checkout），然后运行仓库中的
  `install.sh`：把主题复制到 `/usr/share/sddm/themes/aether`、通过 `zz-aether.conf` 选中它、接入
  postHook 并执行首次同步。它需要 `sudo`，除非传入 `-y` / `--yes`，否则修改前会先确认。卸载时
  需要手动删除主题文件和 SDDM 条目。
- postHook 会在每次配色或壁纸变化时运行，并以 root 身份调用主题的同步脚本。同步会用
  `~/.local/state/aether/scheme.json`，从 `~/.config/aether/templates/sddm-theme.conf`（存在时）
  或随附模板渲染 `theme.conf`；把 `~/.face.icon` / `~/.face` 和当前壁纸或视频复制到主题中；
  并清理 SDDM greeter 缓存，使下次 greeter 启动时读取新文件。
- 主题需要 `qt6-m3shapes-git`；缺少 M3Shapes QML 模块时 greeter 无法加载。设置后重启 SDDM
  （`sudo systemctl restart sddm`）或重启系统。`aether doctor` 会报告主题及其 postHook 是否已
  配置。

## 从上游 Caelestia 迁移

从 upstream `caelestia-dots/shell` 迁移过来时，你的 `shell.json` 仍然可用 —— 下面每个键都是
新增的，并且都有默认值。首次启动时，shell 会一次性把 `~/.config/caelestia`、
`~/.local/state/caelestia` 和 `~/.local/share/caelestia` 复制到对应的 `aether` 目录，并保留旧
目录。

Hyprland 配置属于你，不会被自动重写。如果它仍使用 `caelestia:*` 全局快捷键或
`~/.config/caelestia/hypr-vars.lua`，请用 `hypr/` 中的值更新它 —— 否则新 shell 可以启动，但
按键绑定和 Nexus 设置不会到达它。`aether hypr install` 会在询问后链接 Aether 的版本并备份现有
目录；`aether hypr restore` 会把该备份恢复回来。只有在你想把下面这些设为非默认值时，才需要添加：

```json
"launcher": {
    "favouriteEmojis": [],
    "favouriteClips": []
},
"shimeji": {
    "enabled": false,
    "path": "root:/assets/shimeji/pusheen/",
    "count": 1,
    "autoHide": true,
    "excludedScreens": [],
    "screenCounts": {}
},
"background": {
    "videoWallpaperPaused": false,
    "videoWallpaperSoundEnabled": false,
    "videoWallpaperPauseOnFullscreen": false,
    "videoWallpaperPauseOnTiled": false,
    "videoWallpaperPauseOnAllDisplays": false,
    "videoWallpaperMuteOnMedia": false,
    "desktopLyrics": {
        "enabled": false,
        "autoHide": true,
        "scale": 1.0,
        "position": "bottom-center",
        "alignment": 1,
        "invertColors": false,
        "background": {
            "enabled": false,
            "opacity": 0.7,
            "blur": true
        },
        "shadow": {
            "enabled": true,
            "opacity": 0.7,
            "blur": 0.4
        }
    }
},
"utilities": {
    "quickToggles": [
        { "id": "wallpaper", "enabled": true },
        { "id": "badapple", "enabled": true },
        { "id": "pauseWallpaper", "enabled": true }
    ]
}
```

## 用法

### Shell 补全

软件包会把 bash、zsh 和 fish 补全安装到各自的系统目录。从源码 checkout 或其他安装方式使用时，
直接加载脚本即可：

```sh
eval "$(aether completion bash)"          # bash
eval "$(aether completion zsh)"           # zsh，需在 compinit 之后
aether completion fish | source           # fish
```

补全覆盖子命令、选项、配色名称/口味/变体，以及 Doctor 修复 ID。

可以通过 `aether shell -d`（推荐）或 `qs -p . -n -d` 启动 shell。如有需要，可以省略命令中的
`-d`，让 shell 附着在当前终端上；但通常你会希望它后台运行（这样关闭终端时它不会退出）。

运行 `aether hypr install` 后，Hyprland 会在登录时通过 `hyprland/execs.lua` 启动 shell，按键绑定
也已经接好。

<a id="setup-doctor-and-hyprland-restore"></a>

### Setup、Doctor 与 Hyprland 恢复

- `aether setup` 会打印 Hyprland 配置、aetherfox 和 SDDM 主题的当前状态，在继续前询问，然后
  逐项安装缺失的部分（除非传入 `-y` / `--yes`，否则每一步都会先询问）：链接 Hyprland 配置；
  发现 Firefox profile 时提供 aetherfox 安装（先询问是否下载固定版本的归档，再列出将被覆盖
  的文件）；并打印 SDDM 说明。已安装的步骤会被跳过，因此可以安全地重复运行。它不会替你安装
  SDDM 软件包或主题；安装 `aether-sddm-git` 后请运行 `aether sddm setup`（手动后备为
  `aether sddm install`）。
- `aether doctor` 运行只读健康检查，并为每项检查打印一行结果、提示和可用的安全修复。检查覆盖
  NetworkManager 和 Bluetooth、无线开关、Bluetooth 配对助手、PipeWire/WirePlumber、显示器、
  重复的 shell 实例、重复保存的 Wi-Fi profile、polkit 代理、屏幕共享 portal、Qt 平台主题、鼠标
  指针主题、Wayland 环境提示、Hyprland 配置、aetherfox、SDDM 主题和 postHook、最近崩溃、
  本地插件构建以及磁盘空间。当某项检查报告问题（`bad`）时以非零状态退出；警告不会让命令失败。
- `aether doctor --json` 会打印 `scripts/doctor.py` 输出的原始 JSON 数组，供脚本使用，并保持相同
  的退出状态。
- `aether doctor fix <id> [arg]` 只运行检查所提示的安全修复。已知 ID 有 `rfkill`、`btagent`、
  `polkit`、`portal`、`audio`、`crashes`，以及针对重复 profile 检查列出的残留 Wi-Fi
  profile 的 `forget <uuid>` 和 `keep <uuid>`。它会打印结果，并在修复失败时以非零状态退出。
  **Nexus → Doctor** 使用同一套检查。
- `aether hypr restore [BACKUP] [-y | --yes]` 会从 `aether hypr install` 创建的备份恢复
  `~/.config/hypr`。省略 `BACKUP` 时选择最新的 `~/.config/hypr.aether-backup.*`；显式传入的
  名称/路径只有在它是 `~/.config` 下符合该命名且不是符号链接的备份目录时才有效，其他路径会被
  拒绝。它会显示恢复计划，除非传入 `-y` / `--yes` 否则先询问；
  在替换前先把备份复制到暂存路径；当前配置含有非 Aether 文件时移动到
  `~/.config/hypr.aether-replaced.<timestamp>` 而不是删除；当前配置是 Aether 的链接时只移除
  Aether 创建的符号链接；成功后删除被恢复的备份。如果备份与目标路径重叠，会拒绝执行。

```sh
aether setup
aether doctor
aether doctor --json
aether doctor fix audio
aether hypr restore -y
```

### 快捷键 / IPC

所有按键绑定都可以通过 Hyprland
[global shortcuts](https://wiki.hypr.land/Configuring/Basics/Binds#dbus-global-shortcuts) 访问。
如果你从 [`hypr/`](hypr/README.md) 复制了 Hyprland 配置，按键绑定已经为你配置好。否则，
[`hypr/hyprland/keybinds.lua`](hypr/hyprland/keybinds.lua) 展示了如何调用。

所有 IPC 命令都可以通过 `aether shell ...` 访问，例如：

```sh
aether shell mpris getActive trackTitle
```

运行 `aether shell -s` 可以查看所有可用的 IPC 命令。

### 头像 / 壁纸

仪表板的头像从文件 `~/.face` 读取。你可以点击仪表板中的头像来设置，也可以手动复制或把自己的
图片符号链接到该路径。

壁纸切换器默认从 `~/Pictures/Wallpapers` 读取壁纸。要修改位置，请编辑
`~/.config/aether/shell.json` 中的 `paths.wallpaperDir`。

要设置壁纸，可以在启动器中输入 `>wallpaper` 打开壁纸切换器。也可以直接运行
`aether wallpaper -f <path_to_wallpaper>` 设置壁纸。使用 `aether wallpaper -h` 查看该命令的更多
信息。

## 更新

使用 AUR 包时，重新安装即可：

```sh
yay -S aether-shell-git
```

从 clone 安装时，拉取并像安装时那样重新构建：

```sh
cd $XDG_CONFIG_HOME/quickshell/aether
git pull
cmake --build build
sudo cmake --install build
```

之后用 `aether shell -r -d` 重启 shell，它会终止正在运行的实例并启动新实例。然后运行
`aether doctor` 检查更新后的安装。`aether hypr install` 是幂等的；如果出现 Hyprland 配置警告，
重新运行即可。

### 发布版本与 stable 分支

发布版本是匹配 `v*` 的 GitHub tag。推送这样的 tag 会触发 release workflow，在 GitHub release
中构建并发布两个源码归档：

- `aether-shell-v<version>.tar.gz` —— 带 `REVISION` 文件的 tagged 源码树，文件内容为 commit SHA
  （归档中不包含 VCS/CI 元数据、构建和缓存目录、Nix 文件及 lockfile）；
- `aether-shell-latest.tar.gz` —— 同一个归档的副本，便于获取最新版本。

同一个 workflow 还会把 `stable` 分支强制更新到该 tag 对应的提交。AUR 上的 `aether-shell-git`
跟踪 `main`，而不是 `stable`。如果要基于最新发布而不是 `main` 构建，可以 clone `stable`
或下载 release 归档，并使用与[从源码安装](#from-source)相同的 CMake 命令：

```sh
git clone --branch stable https://github.com/clague/aether-shell.git
```

发布页面上没有预编译二进制文件。

## 卸载

在移除软件包之前，如果你安装过 Hyprland 配置，请先撤销链接。`aether hypr restore` 会恢复原来的
`~/.config/hypr`（除非传入 `-y` / `--yes`，否则会请求确认）；如果你想把 Aether 当前的配置留作
自己的配置，请在移除软件包前复制出来。否则 Hyprland 启动时会遇到指向已删除文件的符号链接。
AUR 包的 pre-remove 消息也会重复这个警告。

使用软件包安装时：`sudo pacman -Rns aether-shell-git`。你的设置位于 `~/.config/aether`、
`~/.local/state/aether` 和 `~/.local/share/aether`，不会被改动，重新安装后会被再次读取；如果
想要全新状态，请自行删除这三个目录。可选配套项目单独卸载：`aether aetherfox uninstall` 会恢复
它替换过的 Firefox 文件；`aether-sddm-git` 可以直接移除，然后由你自行清理 SDDM 配置和 postHook
条目。手动执行 `aether sddm install` 安装的文件不由包管理器管理；卸载时需手动删除
`/usr/share/sddm/themes/aether`、`/etc/sddm.conf.d/zz-aether.conf` 和 postHook 条目。

从源码安装时，`cmake --install` 不会写出可回放的 manifest，因此需要手动移除：删除
`$XDG_CONFIG_HOME/quickshell/aether` 中的 clone，以及 `build/install_manifest.txt` 中列出的文件。

> [!CAUTION]
> 不要运行任何声称可以通过删除配置目录或杀死所有 Quickshell 进程来“清理”安装的脚本。
> `~/.config/aether` 保存的是*你的*设置，不是 shell 的代码；而无差别杀死进程会连带关闭你正在
> 运行的其他内容。本仓库不做这两件事，也不应该加入这样的行为。

<a id="configuring"></a>

## 配置

所有配置项都位于 `~/.config/aether/shell.json`。这个文件默认*不会*创建，必须手动创建。配置文件中
省略的选项会使用默认值。

### Aether 配置段

`aether` 是 schema 中唯一不属于 upstream 的部分。它保存有成本的功能标志和 fork 变体，详见
[功能](#features)：

```json
{
    "aether": {
        "features": {
            "overview": true,
            "videoWallpaper": true,
            "badApple": false,
            "hotspot": true,
            "btAgent": true
        },
        "variants": {
            "audioPopout": "op",
            "overview": "midnight",
            "dock": "midnight"
        }
    }
}
```

每个标志都是普通设置，默认值如上所示。显式设置的值会保持不变；没有预设层来重新解析它。功能
不需要的设置不会出现在 schema 中，并且会产生警告，而不是被静默忽略。

如果某个功能需要创建对象，标志会阻止它被创建，而不是仅仅隐藏它 —— 关闭 `overview` 时，覆盖层
根本不会被构建，而不只是不可见。少数标志只控制某个控件的可见性，因为没有单独的对象需要创建。

`aether` 是全局设置。按显示器覆盖对它不适用，因为按显示器的功能标志没有意义。

### AI 助手

在 **Nexus → Panels → AI Assistant** 中配置提供方：本地 Ollama、OpenRouter、OpenClaw，或任何
兼容 OpenAI 的端点（使用你自己的 URL 和密钥）。助手里的模型标签会列出来端点报告的模型；同一
设置区域中的回退模型字段用于不暴露模型列表的端点。

### 按显示器配置

可以在 `~/.config/aether/monitors/<monitor_name>/shell.json` 中配置按显示器的选项。
用下面的命令列出可用显示器的名称：

```sh
hyprctl monitors -j | jq -r '.[].name'
```

这些文件中的选项会**覆盖**全局配置中的对应选项。按显示器配置中未出现的选项会继承全局配置的
值。


例如，要在名为 `DP-1` 的显示器上自动隐藏栏：

**`~/.config/aether/monitors/DP-1/shell.json`**

```json
{
    "bar": {
        "persistent": false
    }
}
```

> [!NOTE]
> 并非所有选项都支持按显示器覆盖。尤其是以下选项只从全局配置读取，会忽略按显示器配置文件中的
> 对应项。
>
> <details><summary>被忽略的选项</summary>
>
> - `appearance` (`anim`, `transparency`)
> - `general` (`logo`, `apps`, `idle`, `battery`)
> - `bar.workspaces` (`perMonitorWorkspaces`, `specialWorkspaceIcons`, `windowIcons`, `wsIcons`)
> - `bar.tray` (`iconSubs`, `hiddenIcons`)
> - `dashboard` (`mediaUpdateInterval`, `resourceUpdateInterval`)
> - `launcher` (`specialPrefix`, `actionPrefix`, `calcPrefix`, `aiPrefix`, `enableDangerousActions`, `vimKeybinds`,
>   `favouriteApps`, `hiddenApps`, `actions`)
> - `launcher.useFuzzy` (`apps`, `actions`, `schemes`, `variants`, `wallpapers`)
> - `notifs` (`expire`, `fullscreen`, `defaultExpireTimeout`, `fullscreenExpireTimeout`, `actionOnClick`)
> - `lock` (`enabled`, `enableFprint`, `maxFprintTries`, `enableFaceAuth`, `faceAuthProvider`, `maxFaceAuthTries`, `triggerFaceAuthOnWake`, `lockOnStartup`)
> - `nexus` (`networkRescanInterval`)
> - `utilities.gameMode` (all)
> - `utilities.toasts` (all except `fullscreen`)
> - `utilities.vpn` (`enabled`, `provider`)
> - `services` (`weatherLocation`, `useFahrenheit`, `useFahrenheitPerformance`, `useTwelveHourClock`,
>   `gpuType`, `visualiserBars`, `audioIncrement`, `brightnessIncrement`, `maxVolume`, `smartScheme`,
>   `defaultPlayer`, `playerAliases`, `lyricsBackend`)
> - `paths` (`wallpaperDir`, `lyricsDir`)>> </details>

### Hyprland 配置

shell 把它负责的 Hyprland 侧设置保存在 `~/.config/aether/hypr-vars.lua`，这是 dotfiles 中的
`hyprland.lua` 合并到 `variables` 的覆盖表。Nexus 只写入你修改过的键；清除某个键（行上的垃圾桶
图标）会恢复 `~/.config/hypr/variables.lua` 中的值。

有些选项需要 upstream `variables.lua` 中未定义的变量 —— gaps/border 和 opacity 的变量已经存在，
但 glass、motion 和 overview blur 规则没有。完整配置文件（包含这些新增项的完整副本，而不是
片段）位于 `hypr/`：

| 路径 | 放到位置 |
|---|---|
| `hypr/hyprland.lua` | `~/.config/hypr/hyprland.lua` |
| `hypr/variables.lua` | `~/.config/hypr/variables.lua` |
| `hypr/hyprland/` | `~/.config/hypr/hyprland/` |
| `hypr/utils/` | `~/.config/hypr/utils/` |
| `hypr/scheme/default.lua` | `~/.config/hypr/scheme/default.lua` |

该目录包含消费 Nexus 写入的变量的所有模块，因此 Hyprland 设置页面可以按原样工作。把它复制到
dotfiles checkout 上，保留用户自己的 `hypr-user.lua` 和 `hyprmoncfg-monitors.lua`。保持与
checkout 同步；`hypr/README.md` 将每个 Nexus 设置映射到它写入的键。如果某个键缺失，设置仍会
实时应用，但不会在 Hyprland 重启后保留。

### 示例配置

> [!WARNING]
> 示例配置包含 `shell.json` 中的**所有**配置选项。**不**建议把整个配置复制粘贴到
> `shell.json`，因为选项或其默认值可能在更新中变化，导致配置过时。
>
> 它旨在作为所有可用选项的参考；你应该只把你想修改的选项添加到 `shell.json`。

<details><summary>示例配置</summary>

```json
{
    "ai": {
        "activeOllamaModel": "llama3",
        "activeProvider": "ollama",
        "customApiKey": "",
        "customModel": "",
        "customUrl": "",
        "defaultOllamaModel": "llama3",
        "defaultProvider": "ollama",
        "enableCelestialMode": false,
        "enableCustom": false,
        "enableOllama": true,
        "enableOpenClaw": false,
        "enableOpenRouter": false,
        "ollamaModel": "llama3",
        "ollamaUrl": "http://localhost:11434",
        "openClawModel": "openclaw/default",
        "openClawToken": "",
        "openClawUrl": "http://127.0.0.1:18789",
        "openRouterApiKey": "",
        "openRouterModel": "openrouter/auto",
        "openRouterUrl": "https://openrouter.ai/api/v1",
        "recentModels": [],
        "saveChatHistory": true,
        "snapToDefaultOllama": true
    },
    "appearance": {
        "anim": {
            "durations": {
                "scale": 1
            }
        },
        "deformScale": 1,
        "font": {
            "body": {
                "family": "GoogleSansFlex",
                "large": {
                    "family": "",
                    "italic": false,
                    "size": 16,
                    "vaxes": {
                        "ROND": 25
                    },
                    "weight": 400
                },
                "medium": {
                    "family": "",
                    "italic": false,
                    "size": 14,
                    "vaxes": {
                        "ROND": 25
                    },
                    "weight": 400
                },
                "small": {
                    "family": "",
                    "italic": false,
                    "size": 12,
                    "vaxes": {
                        "ROND": 25
                    },
                    "weight": 400
                }
            },
            "clock": "Rubik",
            "headline": {
                "family": "GoogleSansFlex",
                "large": {
                    "family": "",
                    "italic": false,
                    "size": 32,
                    "vaxes": {
                        "ROND": 25
                    },
                    "weight": 500
                },
                "medium": {
                    "family": "",
                    "italic": false,
                    "size": 28,
                    "vaxes": {
                        "ROND": 25
                    },
                    "weight": 500
                },
                "small": {
                    "family": "",
                    "italic": false,
                    "size": 24,
                    "vaxes": {
                        "ROND": 25
                    },
                    "weight": 500
                }
            },
            "icon": {
                "extraLarge": {
                    "family": "",
                    "italic": false,
                    "size": 36,
                    "vaxes": {},
                    "weight": 400
                },
                "family": "Material Symbols Rounded",
                "large": {
                    "family": "",
                    "italic": false,
                    "size": 24,
                    "vaxes": {},
                    "weight": 400
                },
                "medium": {
                    "family": "",
                    "italic": false,
                    "size": 18,
                    "vaxes": {},
                    "weight": 400
                },
                "small": {
                    "family": "",
                    "italic": false,
                    "size": 15,
                    "vaxes": {},
                    "weight": 400
                }
            },
            "label": {
                "family": "GoogleSansFlex",
                "large": {
                    "family": "",
                    "italic": false,
                    "size": 14,
                    "vaxes": {
                        "ROND": 25
                    },
                    "weight": 500
                },
                "medium": {
                    "family": "",
                    "italic": false,
                    "size": 12,
                    "vaxes": {
                        "ROND": 25
                    },
                    "weight": 500
                },
                "small": {
                    "family": "",
                    "italic": false,
                    "size": 11,
                    "vaxes": {
                        "ROND": 25
                    },
                    "weight": 400
                }
            },
            "mono": {
                "family": "CaskaydiaCove NF",
                "large": {
                    "family": "",
                    "italic": false,
                    "size": 16,
                    "vaxes": {},
                    "weight": 400
                },
                "medium": {
                    "family": "",
                    "italic": false,
                    "size": 14,
                    "vaxes": {},
                    "weight": 400
                },
                "small": {
                    "family": "",
                    "italic": false,
                    "size": 12,
                    "vaxes": {},
                    "weight": 400
                }
            },
            "scale": 1,
            "title": {
                "family": "GoogleSansFlex",
                "large": {
                    "family": "",
                    "italic": false,
                    "size": 22,
                    "vaxes": {
                        "ROND": 25
                    },
                    "weight": 500
                },
                "medium": {
                    "family": "",
                    "italic": false,
                    "size": 16,
                    "vaxes": {
                        "ROND": 25
                    },
                    "weight": 500
                },
                "small": {
                    "family": "",
                    "italic": false,
                    "size": 14,
                    "vaxes": {
                        "ROND": 25
                    },
                    "weight": 500
                }
            },
            "workspaces": "Rubik"
        },
        "padding": {
            "scale": 1
        },
        "pitchBlack": false,
        "rounding": {
            "scale": 1
        },
        "spacing": {
            "scale": 1
        },
        "transparency": {
            "base": 0.85,
            "enabled": false,
            "layers": 0.4
        }
    },
    "audio": {
        "sounds": {
            "cameraClick": true,
            "chargingStarted": true,
            "disabledNotifApps": [],
            "effectTick": true,
            "enabled": true,
            "lock": true,
            "lowBattery": true,
            "notificationSound": "Iapetus.wav",
            "notificationVolume": 1,
            "screenRecord": true,
            "sfxVolume": 1,
            "unlock": true
        }
    },
    "general": {
        "logo": "",
        "showOverFullscreen": false,
        "mediaGifSpeedAdjustment": 300,
        "sessionGifSpeed": 0.7,
        "apps": {
            "terminal": ["foot"],
            "audio": ["pwvucontrol"],
            "playback": ["mpv"],
            "explorer": ["thunar"]
        },
        "idle": {
            "lockBeforeSleep": true,
            "inhibitWhenAudio": true,
            "inhibitWhenCharging": false,
            "timeouts": [
                {
                    "timeout": 180,
                    "idleAction": "lock",
                    "inhibitWhenAudio": false,
                    "inhibitWhenCharging": false,
                    "respectInhibitors": true
                },
                {
                    "timeout": 300,
                    "idleAction": "dpms off",
                    "returnAction": "dpms on"
                },
                {
                    "timeout": 600,
                    "idleAction": ["suspendThenHibernate"]
                }
            ]
        },
        "battery": {
            "warnLevels": [
                {
                    "level": 20,
                    "title": "Low battery",
                    "message": "You might want to plug in a charger",
                    "icon": "battery_android_frame_2"
                },
                {
                    "level": 10,
                    "title": "Did you see the previous message?",
                    "message": "You should probably plug in a charger <b>now</b>",
                    "icon": "battery_android_frame_1"
                },
                {
                    "level": 5,
                    "title": "Critical battery level",
                    "message": "PLUG THE CHARGER RIGHT NOW!!",
                    "icon": "battery_android_alert",
                    "critical": true
                }
            ],
            "criticalLevel": 3
        }
    },
    "background": {
        "desktopClock": {
            "background": {
                "blur": true,
                "enabled": false,
                "opacity": 0.7
            },
            "enabled": false,
            "invertColors": false,
            "position": "bottom-right",
            "scale": 1,
            "shadow": {
                "blur": 0.4,
                "enabled": true,
                "opacity": 0.7
            }
        },
        "desktopLyrics": {
            "alignment": 1,
            "autoHide": true,
            "background": {
                "blur": true,
                "enabled": false,
                "opacity": 0.7
            },
            "enabled": false,
            "invertColors": false,
            "position": "bottom-center",
            "scale": 1,
            "shadow": {
                "blur": 0.4,
                "enabled": true,
                "opacity": 0.7
            }
        },
        "enabled": true,
        "videoWallpaperMuteOnMedia": false,
        "videoWallpaperPauseOnAllDisplays": false,
        "videoWallpaperPauseOnFullscreen": false,
        "videoWallpaperPauseOnTiled": false,
        "videoWallpaperPaused": false,
        "videoWallpaperSoundEnabled": false,
        "visualiser": {
            "autoHide": true,
            "blur": false,
            "enabled": false,
            "renderer": "gpu",
            "rounding": 1,
            "spacing": 1,
            "centerGap": 0.2
        },
        "wallpaperEnabled": true
    },
    "bar": {
        "activeWindow": {
            "compact": false,
            "inverted": false,
            "showOnHover": true
        },
        "clock": {
            "background": false,
            "showDate": false,
            "showIcon": true
        },
        "dock": {
            "monitorCenter": true,
            "recolourIcons": false
        },
        "dragThreshold": 20,
        "peripheralBatteryExcluded": [],
        "statusIcons": [
            {
                "id": "lockStatus",
                "enabled": true
            },
            {
                "id": "audio",
                "enabled": false
            },
            {
                "id": "microphone",
                "enabled": false
            },
            {
                "id": "kbLayout",
                "enabled": false
            },
            {
                "id": "network",
                "enabled": true
            },
            {
                "id": "bluetooth",
                "enabled": true
            },
            {
                "id": "battery",
                "enabled": true
            },
            {
                "id": "peripheralBattery",
                "enabled": false
            },
            {
                "id": "notifications",
                "enabled": true
            }
        ],
        "tray": {
            "background": false,
            "compact": false,
            "hiddenIcons": [],
            "iconSubs": [],
            "recolour": false
        },
        "workspaces": {
            "activeIndicator": true,
            "activeLabel": " \udb82\udfaf",
            "activeTrail": false,
            "capitalisation": "preserve",
            "label": "\uf444 ",
            "maxWindowIcons": 5,
            "occupiedBg": false,
            "occupiedLabel": " \udb82\udfaf",
            "perMonitorWorkspaces": true,
            "showWindows": true,
            "showWindowsOnSpecialWorkspaces": true,
            "shown": 5,
            "specialWorkspaceIcons": [],
            "useIcon": true,
            "windowIcons": [
                {
                    "icon": "sports_esports",
                    "regex": "steam(_app_(default|[0-9]+))?"
                }
            ],
            "wsIcons": []
        }
    },
    "border": {
        "rounding": 25,
        "smoothing": 20,
        "thickness": 10,
        "screenRounding": 0
    },
    "dashboard": {
        "colorizeMediaGif": true,
        "dragThreshold": 50,
        "enabled": true,
        "mediaUpdateInterval": 500,
        "performance": {
            "showBattery": true,
            "showCpu": true,
            "showGpu": true,
            "showMemory": true,
            "showNetwork": true,
            "showStorage": true
        },
        "profilePicShape": 9,
        "resourceUpdateInterval": 1000,
        "showDashboard": true,
        "showHyprlandSplash": false,
        "showMedia": true,
        "showOnHover": true,
        "showPerformance": true,
        "showTerminal": true,
        "showWeather": true
    },
    "enabled": true,
    "general": {
        "apps": {
            "audio": [
                "pavucontrol"
            ],
            "explorer": [
                "thunar"
            ],
            "playback": [
                "mpv"
            ],
            "terminal": [
                "foot"
            ]
        },
        "battery": {
            "criticalLevel": 3,
            "warnLevels": [
                {
                    "icon": "battery_android_frame_2",
                    "level": 20,
                    "message": "You might want to plug in a charger",
                    "title": "Low battery"
                },
                {
                    "icon": "battery_android_frame_1",
                    "level": 10,
                    "message": "You should probably plug in a charger <b>now</b>",
                    "title": "Did you see the previous message?"
                },
                {
                    "critical": true,
                    "icon": "battery_android_alert",
                    "level": 5,
                    "message": "PLUG THE CHARGER RIGHT NOW!!",
                    "title": "Critical battery level"
                }
            ]
        },
        "idle": {
            "inhibitWhenAudio": true,
            "lockBeforeSleep": true,
            "timeouts": [
                {
                    "idleAction": "lock",
                    "timeout": 180
                },
                {
                    "idleAction": "dpms off",
                    "returnAction": "dpms on",
                    "timeout": 300
                },
                {
                    "idleAction": [
                        "loginctl",
                        "suspend"
                    ],
                    "timeout": 600
                }
            ]
        },
        "logo": "",
        "mediaGifSpeedAdjustment": 300,
        "sessionGifSpeed": 0.7,
        "showOverFullscreen": false
    },
    "launcher": {
        "actionPrefix": ">",
        "aiPrefix": "?",
        "calcPrefix": "=",
        "actions": [
            {
                "command": [
                    "autocomplete",
                    "calc"
                ],
                "description": "Do simple math equations (powered by Qalc)",
                "icon": "calculate",
                "name": "Calculator"
            },
            {
                "command": [
                    "autocomplete",
                    "scheme"
                ],
                "description": "Change the current colour scheme",
                "icon": "palette",
                "name": "Scheme"
            },
            {
                "command": [
                    "autocomplete",
                    "wallpaper"
                ],
                "description": "Change the current wallpaper",
                "icon": "image",
                "name": "Wallpaper"
            },
            {
                "command": [
                    "autocomplete",
                    "variant"
                ],
                "description": "Change the current scheme variant",
                "icon": "colors",
                "name": "Variant"
            },
            {
                "command": [
                    "aether",
                    "wallpaper",
                    "-r"
                ],
                "description": "Switch to a random wallpaper",
                "icon": "casino",
                "name": "Random"
            },
            {
                "command": [
                    "setMode",
                    "light"
                ],
                "description": "Change the scheme to light mode",
                "icon": "light_mode",
                "name": "Light"
            },
            {
                "command": [
                    "setMode",
                    "dark"
                ],
                "description": "Change the scheme to dark mode",
                "icon": "dark_mode",
                "name": "Dark"
            },
            {
                "command": [
                    "loginctl",
                    "poweroff"
                ],
                "dangerous": true,
                "description": "Shutdown the system",
                "icon": "power_settings_new",
                "name": "Shutdown"
            },
            {
                "command": [
                    "loginctl",
                    "reboot"
                ],
                "dangerous": true,
                "description": "Reboot the system",
                "icon": "cached",
                "name": "Reboot"
            },
            {
                "command": [
                    "hyprctl",
                    "dispatch",
                    "exit"
                ],
                "dangerous": true,
                "description": "Log out of the current session",
                "icon": "exit_to_app",
                "name": "Logout"
            },
            {
                "command": [
                    "loginctl",
                    "lock-session"
                ],
                "description": "Lock the current session",
                "icon": "lock",
                "name": "Lock"
            },
            {
                "command": [
                    "loginctl",
                    "suspend"
                ],
                "description": "Suspend then hibernate",
                "icon": "bedtime",
                "name": "Sleep"
            },
            {
                "command": [
                    "aether",
                    "shell",
                    "nexus",
                    "open"
                ],
                "description": "Configure the shell",
                "icon": "settings",
                "name": "Settings"
            },
            {
                "command": [
                    "autocomplete",
                    "emoji"
                ],
                "description": "Pick an emoji to copy",
                "icon": "emoji_emotions",
                "name": "Emoji"
            },
            {
                "command": [
                    "autocomplete",
                    "clipboard"
                ],
                "description": "View clipboard history",
                "icon": "content_paste",
                "name": "Clipboard"
            },
            {
                "command": [
                    "autocomplete",
                    "windows"
                ],
                "description": "Switch to another window",
                "enabled": true,
                "icon": "apps",
                "name": "Windows"
            },
            {
                "command": [
                    "autocomplete",
                    "keybinds"
                ],
                "description": "View all keybinds",
                "icon": "keyboard",
                "name": "Keybinds"
            }
        ],
        "dragThreshold": 50,
        "enableDangerousActions": false,
        "enabled": true,
        "favouriteApps": [],
        "favouriteClips": [],
        "favouriteEmojis": [],
        "hiddenApps": [],
        "maxShown": 7,
        "maxWallpapers": 9,
        "showOnHover": false,
        "specialPrefix": "@",
        "useFuzzy": {
            "actions": false,
            "apps": false,
            "clipboard": false,
            "emoji": false,
            "schemes": false,
            "variants": false,
            "wallpapers": false
        },
        "vimKeybinds": false
    },
    "lock": {
        "enabled": true,
        "hidden": false,
        "useWallpaper": false,
        "enableFprint": true,
        "hideNotifs": false,
        "maxFprintTries": 3,
        "profilePicShape": 12,
        "recolourLogo": true,
        "enableFaceAuth": true,
        "faceAuthProvider": "Howdy",
        "maxFaceAuthTries": 3,
        "triggerFaceAuthOnWake": true
    },
    "nexus": {
        "networkRescanInterval": 15000,
        "wallpapersPerRow": 4
    },
    "notifs": {
        "actionOnClick": false,
        "clearThreshold": 0.3,
        "defaultExpireTimeout": 5000,
        "expandThreshold": 20,
        "expire": true,
        "fullscreen": "on",        "fullscreenExpireTimeout": 2000,
        "groupPreviewNum": 3,
        "openExpanded": false
    },
    "osd": {
        "enableBrightness": true,
        "enableMicrophone": false,
        "enabled": true,
        "hideDelay": 2000,
        "showOnHover": true
    },
    "paths": {
        "cacheDir": "/home/dim/.cache/aether",
        "lockNoNotifsPic": "root:/assets/dino.png",
        "lyricsDir": "/home/dim/Music/Lyrics/",
        "mediaGif": "root:/assets/bongocat.gif",
        "noNotifsPic": "root:/assets/dino.png",
        "sessionGif": "root:/assets/kurukuru.gif",
        "wallpaperDir": "/home/dim/Pictures/Wallpapers"
    },
    "services": {
        "audioIncrement": 0.1,
        "brightnessIncrement": 0.1,
        "defaultPlayer": "Spotify",
        "gpuType": "",
        "lyricsBackend": "Auto",
        "maxVolume": 1,
        "playerAliases": [
            {
                "from": "com.github.th_ch.youtube_music",
                "to": "YT Music"
            }
        ],
        "smartScheme": true,
        "useFahrenheit": true,
        "useFahrenheitPerformance": false,
        "useTwelveHourClock": true,
        "visualiserBars": 60,
        "weatherLocation": ""    },    "session": {
        "commands": {
            "hibernate": [
                "loginctl",
                "hibernate"
            ],
            "logout": [
                "hyprctl",
                "dispatch",
                "exit"
            ],
            "reboot": [
                "loginctl",
                "reboot"
            ],
            "shutdown": [
                "loginctl",
                "poweroff"
            ],
            "lock": [
                "loginctl",
                "lock-session"
            ]
        },
        "dragThreshold": 30,
        "enabled": true,
        "icons": {
            "hibernate": "downloading",
            "logout": "logout",
            "reboot": "cached",
            "shutdown": "power_settings_new",
            "lock": "lock"
        },
        "vimKeybinds": false
    },
    "shimeji": {
        "autoHide": true,
        "count": 1,
        "enabled": true,
        "excludedScreens": [],
        "path": "root:/assets/shimeji/pusheen/",
        "screenCounts": {}
    },
    "sidebar": {
        "enabled": true,
        "showOnHover": false,
        "minHoverThreshold": 200,
        "dragThreshold": 80
    },
    "utilities": {
        "enabled": true,
        "maxToasts": 4,
        "showOnHover": true,
        "quickToggles": [
            {
                "enabled": true,
                "id": "wifi"
            },
            {
                "enabled": true,
                "id": "bluetooth"
            },
            {
                "enabled": true,
                "id": "quickshare"
            },
            {
                "enabled": true,
                "id": "mic"
            },
            {
                "enabled": true,
                "id": "settings"
            },
            {
                "enabled": true,
                "id": "gameMode"
            },
            {
                "enabled": true,
                "id": "dnd"
            },
            {
                "enabled": false,
                "id": "vpn"
            },
            {
                "enabled": true,
                "id": "wallpaper"
            },
            {
                "enabled": true,
                "id": "badapple"
            }
        ],
        "gameMode": {
            "autoEnable": true,
            "autoEnableRegexes": [],
            "disableDesktopLyrics": true,
            "disableShimeji": true,
            "disableShellTransparency": true,
            "disableToastTransparency": true,
            "disableVisualizer": true,
            "options": {
                "animations:enabled": 0,
                "decoration:shadow:enabled": 0,
                "decoration:blur:enabled": 0,
                "general:gaps_in": 0,
                "general:gaps_out": 0,
                "general:border_size": 1,
                "decoration:rounding": 0,
                "decoration:active_opacity": 1,
                "decoration:inactive_opacity": 1,
                "decoration:fullscreen_opacity": 1,
                "general:allow_tearing": 1
            }
        },
        "toasts": {
            "audioInputChanged": true,
            "audioOutputChanged": true,
            "capsLockChanged": true,
            "chargingChanged": true,
            "configLoaded": true,
            "dndChanged": true,
            "fullscreen": "off",
            "gameModeChanged": true,
            "kbLayoutChanged": true,
            "kbLimit": true,
            "nowPlaying": false,
            "numLockChanged": true,
            "transparency": false,
            "transparencyBase": 0.85,
            "vpnChanged": true
        },
        "vpn": {
            "enabled": false,
            "provider": []
        }
    },
    "winfo": {}
}
```

</details>

### 高级配置

> [!CAUTION]
> 除非你清楚自己在做什么，否则不要修改这些选项。这些选项控制 shell 内部使用的 token，
> 修改错误可能导致视觉问题。可用选项可能随版本变化或移除，恕不另行通知。

单独的 `~/.config/aether/shell-tokens.json` 文件允许修改内部 token，而无需改动 shell 源码。
这些 token 影响视觉元素的尺寸和外观，包括单独的圆角、间距、内边距、字号、动画时长和曲线，
以及某些组件的大小。`shell.json` 中的外观缩放值会与这些基础 token 值相乘，得出最终计算值。

按显示器的 token 覆盖也可以放在
`~/.config/aether/monitors/<monitor_name>/shell-tokens.json`。

<a id="home-manager-module"></a>

### Home Manager 模块

NixOS 用户还可以使用 Home Manager 模块。

<details><summary><code>home.nix</code></summary>

```nix
programs.caelestia = {
  enable = true;
  systemd = {
    enable = false; # if you prefer starting from your compositor
    target = "graphical-session.target";
    environment = [];
  };
  settings = {
    bar.statusIcons = [
      { id = "lockStatus"; enabled = true; }
      { id = "network"; enabled = true; }
      { id = "bluetooth"; enabled = true; }
      { id = "battery"; enabled = false; }
    ];
    paths.wallpaperDir = "~/Images";
  };
  cli = {
    enable = true; # Also puts the aether command on PATH
    settings = {
      theme.enableGtk = false;
    };
  };
};
```

该模块会自动把具备**完整功能**的 shell 加入 PATH。CLI 不是必需的；不过你可以启用并配置它。

</details>

## FAQ

### 需要帮助或支持？

在 [clague/aether-shell/issues](https://github.com/clague/aether-shell/issues) 提交 issue。
如果 bug 在某个 upstream 的原始安装中也能复现，通常最好向上游报告；它们有自己的 tracker。

### Shell 卡顿或撕裂！

大多数情况下是 VRR。这是一个设置：**Nexus → Hyprland → Variables → Variable refresh
rate**，它会把覆盖值写入 `~/.config/aether/hypr-vars.lua`。要手动设置，请把下面内容添加到
`~/.config/aether/hypr-user.lua`：

```lua
hl.config({ misc = { vrr = 0 } })
```

### 如何给 Polkit 对话框启用模糊？

该对话框是名为 `aether-polkit` 的 layer surface。把下面内容添加到
`~/.config/aether/hypr-user.lua`：

```lua
hl.layer_rule({ match = { namespace = "aether-polkit" }, blur = true, ignore_alpha = 0.1 })
```

### 我想自己修改 Hyprland 配置！

`~/.config/hypr` 属于你；正常使用时 shell 只写入 `~/.config/aether/hypr-vars.lua`。
`aether hypr install` 只会在询问后把 Aether 的配置链接进去，并把旧目录移到备份；
`aether hypr restore [BACKUP]` 会安全地恢复该备份。hypr-vars 文件会合并覆盖 `variables.lua`。
设置页面未覆盖的内容，请编辑 `~/.config/aether/hypr-user.lua`：它在各模块之后加载，也是
**Nexus → Hyprland → User configuration** 打开的文件。

### 我想自己修改其他内容！

参见[安装](#installation)章节 —— shell 从 clone 运行，所以修改它就是在修改源码。

### 我想禁用\_\_\_功能！

两个 fork 新增的大部分内容都是 `aether.features` 下的开关 —— 见[功能](#features)，或打开该功能
自己的设置页面。其余内容在[配置](#configuring)中。如果没有对应选项，请提交 feature request。

### 如何让配色随壁纸变化？

在启动器中输入 `>wallpaper` 或运行 `aether wallpaper` 设置壁纸，并在启动器中输入 `>scheme` 或
运行 `aether scheme set` 将配色设为动态方案，例如：

```sh
aether wallpaper -f <path_to_wallpaper>
aether scheme set -n dynamic
```

### 我的壁纸没有出现在启动器里！

启动器默认从 `~/Pictures/Wallpapers` 读取壁纸。你可以在配置中修改。另外，启动器一次只会显示
奇数个壁纸。如果你只有 2 张壁纸，可以考虑增加一些（或者只放一张）。

<a id="credits"></a>

## 致谢

这个 shell 是三个 GPL-3.0 项目的合并，Aether 层以下的一切都来自它们：

-   [caelestia-dots/shell](https://github.com/caelestia-dots/shell) —— 本仓库跟踪的 upstream。
    通过 merge 跟随，绝不 rebase。
-   [dim-ghub/midnight-shell](https://github.com/dim-ghub/midnight-shell) —— 基线。
    启动器、壁纸引擎、栏、剪贴板和 emoji 选择器、QuickShare、游戏，以及“功能”中提到的大部分
    内容。
-   [OVERxPOWERED/op-caelestia-shell](https://github.com/OVERxPOWERED/op-caelestia-shell) ——
    概览、Dock、主题管理器、hotspot 和 Bluetooth agent 等工作。

`docs/provenance.md` 逐文件记录了来源。

感谢 Hyprland Discord 社区（尤其是 #rice-discussion 里的朋友）提供的帮助和建议！

特别感谢 [@outfoxxed](https://github.com/outfoxxed) 制作 Quickshell，并努力修复问题、实现各种
功能请求。

也特别感谢 [@end_4](https://github.com/end-4) 的 [配置](https://github.com/end-4/dots-hyprland)，
它帮助我学习如何使用 Quickshell。

最后，感谢所有给我灵感的配置（目前只有一个）：

-   [Axenide/Ax-Shell](https://github.com/Axenide/Ax-Shell)
