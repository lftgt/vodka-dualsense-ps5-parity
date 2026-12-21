# vodka-dualsense-ps5-parity

给 Windows 上的 VODKA 启动器（GTA6 Xbox 版移植用的那套）换上一个核心，让 **DualSense（PS5 手柄）按 PS5 版游戏的方式工作**。

本仓库只有编译脚本、安装脚本和说明。补丁本身来自 VODKA 社区的
[skuza-oss/vodka PR #544](https://github.com/skuza-oss/vodka/pull/544)（作者 AtomicMarshmallow），
截至 2026-12-21 这个 PR 还没有被官方合并，所以官方版核心里没有这些效果。

English: scripts to build VODKA with [PR #544](https://github.com/skuza-oss/vodka/pull/544)
(PS5 DualSense behaviour through SDL) and to install it as a second core next to the official one.
Download the prebuilt core from Releases, unzip, close the launcher and run `安装.cmd`.
GPL-3.0-or-later, same as VODKA.

## 它改了什么

只在接 DualSense 时生效，其它手柄和手柄之外的体验与官方核心完全一致。

| 项目 | 官方核心 | PS5 同等效果核心 |
|---|---|---|
| 触觉震动 | 增益 +8 dB | 增益 +20 dB（PS5 版的数值），并滤掉 1.5 kHz 以上成分，避免折返成杂音 |
| 马达震动 | 移植版的等级 | PS5 版游戏的马达等级（车里不再一直嗡嗡震，撞击才明显） |
| 引擎触觉 | 越踩越弱 | 用 PS5 版的设置，油门踩到底时最强 |
| R2 / 油门 | 无 | PS5 版才有的 R2 卡点和“自适应限速器”（按住 R2 不动时保持车速） |
| 扳机、灯条 | 移植版的处理方式 | 按 PS5 的方式发给手柄 |
| 手柄扬声器 | 不用 | PS5 版的 Pad 音频组（手机声等）走手柄扬声器 |

画面、性能、着色器管线缓存、存档、启动器设置都和官方核心共用。

## 使用条件

- DualSense 用 **USB 线**连接。蓝牙连接时没有触觉震动和扬声器通道，只剩马达震动。
- 启动器里“PlayStation 输入”保持“自动”或选 SDL。
- 不要和 `mods\ds-haptics` 之类的触觉增益补丁一起用，也不要设置环境变量 `LARP_HAPTICS_GAIN_DB`，
  否则增益会叠加。
- 换核心后的第一次启动会多做一遍“管线预热”（约 1 到 2 分钟），已经编译好的着色器仍然复用。

## 安装（用编译好的核心）

1. 到 [Releases](../../releases) 下载 `vodka-ps5-parity-v0.8.1-win64.zip` 并解压。
2. 核对 `BUILD-INFO.txt` 里的 SHA256 与 `vodka.exe` 一致。
3. 关闭 VODKA 启动器和游戏。
4. 双击 `安装.cmd`。它会：
   - 找到你的官方 VODKA 文件夹（从启动器配置里读，读不到就问你）；
   - 在旁边新建 `vodka-0.8.1-ps5-parity` 文件夹，从官方文件夹复制运行库、着色器替换文件和 `SDL3.dll`，
     再放入补丁版 `vodka.exe`；
   - 询问是否现在把启动器切换到新核心。

官方文件夹、存档、缓存、设置都不会被修改。

## 切换回官方核心

两种方法任选：

- 双击核心文件夹里的 `切换回官方原版核心.cmd`；
- 或者双击 `切换到PS5同等效果核心.cmd` 再切回来。

切换只改启动器配置里的一个路径（核心程序的位置），改之前会自动备份配置。

## 自己编译

需要 Rust（rustup，默认的 MSVC 工具链）、Visual Studio 2022 的“使用 C++ 的桌面开发”和 Windows SDK。

```powershell
powershell -ExecutionPolicy Bypass -File build\build-parity.ps1
```

脚本会下载源码、配置 crates 镜像（默认 rsproxy.cn，国内可直接用）、按 VODKA 官方发布脚本
相同的参数编译（fat LTO，约 10 到 15 分钟，内存占用十几 GB），然后校验产物里确实带有补丁。

产物在 `%LOCALAPPDATA%\vodka-ps5-parity-build\out\vodka.exe`。接着安装：

```powershell
powershell -ExecutionPolicy Bypass -File install\install-parity-core.ps1 -ParityExe "<上面的路径>"
```

说明：

- 工作目录必须是纯英文路径，脚本检测到中文时会自动改用 `C:\Users\Public\vodka-ps5-parity-build`。
- 默认编译的提交 `8d73158a` 是 GitHub 为 PR #544 自动生成的合并结果。PR 更新后这个提交会变，
  届时请用 `-Commit` 指定新的提交号；PR 被官方合并后，直接换成官方的版本号即可。

`build\check-hook-sites.py` 是一个静态检查工具，不起游戏就能核对补丁的挂钩位置是否匹配你手上的
游戏文件：

```powershell
python build\check-hook-sites.py "<游戏目录>\game_scarlett_master.exe"
```

每一行都应该是 `OK`。

## 确认已经生效

启动一次游戏后，在 `%APPDATA%\app.skuza.vodka\logs\launcher.log` 里搜索 `DualSense`，应当能看到：

```
DualSense: haptics: as on the PS5 while a DualSense is connected
DualSense: connected; the PS5 build's triggers, light bar, rumble and haptics bluetooth=false
```

`bluetooth=false` 表示手柄是有线连接，触觉震动和扬声器可用。

## 常见问题

**触觉震动没有感觉。** 确认手柄是 USB 有线连接；在 Windows 的声音设置里，
“DualSense Wireless Controller” 这个设备的音量就是触觉强度，调到 100%。

**触觉过大或声音破。** 检查是否同时开了 `mods\ds-haptics` 或设置了 `LARP_HAPTICS_GAIN_DB`，两者只能留一个。

**启动器提示核心版本不一致。** 这是正常的，因为用的是自定义核心，直接继续即可。

## 来源与许可

- 核心：[skuza-oss/vodka](https://github.com/skuza-oss/vodka)，GPL-3.0-or-later。
- 补丁：[PR #544 feat(dualsense): PS5 DualSense behaviour through SDL](https://github.com/skuza-oss/vodka/pull/544)，
  作者 AtomicMarshmallow，移植自 Chris346logo/dualsense-ps5-parity。
- 本仓库的脚本同样以 GPL-3.0-or-later 发布，见 [LICENSE](LICENSE)。Releases 里的 `vodka.exe`
  是上述源码按 `build\build-parity.ps1` 原样编译的结果，源码可通过脚本中的提交号取得。

## 免责声明

这是非官方的个人整理，与 VODKA、Take-Two、Sony 均无关。使用它需要你自己持有游戏；
手柄之外的游戏体验以官方核心为准。
