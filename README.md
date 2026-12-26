# VitalsBar

macOS 菜单栏系统监控小组件（原生 Swift / AppKit + SwiftUI，macOS 13+）。

![概览](Docs/screenshots/preview-overview.png)

## 功能

**菜单栏常驻显示**（可在设置里选择显示哪些）

- CPU 使用率、内存使用量、磁盘容量：进度条 + 百分比（超过阈值变为橙 / 红色）
- 网络实时上行 / 下行速度
- 左键打开面板，右键弹出快捷菜单（打开面板 / 开机自动启动 / 关于 VitalsBar / 退出）

![菜单栏](Docs/screenshots/preview-statusbar.png)

**下拉面板**（四个页签）

| 页签 | 内容 |
|---|---|
| 概览 | CPU / 内存 / 磁盘 / 网络的当前值、明细与 60 秒迷你趋势图；点击任一行切换下方的历史趋势大图（1 分 / 5 分 / 15 分 / 1 小时，附当前、平均、峰值；**悬停图表可查看时间戳与各序列数值**） |
| 网络 | 所有已连接网络接口：名称、类型、IPv4 / IPv6、MAC、网关、Wi-Fi 名称（SSID）、链路速率、实时速率与累计流量；未连接接口折叠显示 |
| 应用 | 资源占用 Top 10，可按内存 / CPU / 网络排序，同一 `.app` 内的 Helper 进程自动合并 |
| 设置 | 菜单栏显示项、百分比数字、**图表 X 轴标签（时间 / 距现在的时长）**、刷新间隔、开机自启、退出 |

![网络](Docs/screenshots/preview-network.png)

**关于**

右键菜单 →「关于 VitalsBar」：展示应用名称与版本、开发者（林晓州）、个人网站 [linxiaozhou.com](https://linxiaozhou.com)，以及 MIT 协议和项目 GitHub 地址（[KKDestiny/VitalsBar](https://github.com/KKDestiny/VitalsBar)）。

![关于](Docs/screenshots/preview-about.png)

## 构建

只需要 Command Line Tools（无需完整 Xcode）：

```bash
./Scripts/build.sh            # 生成 dist/VitalsBar.app（release，Universal：arm64 + x86_64）
open dist/VitalsBar.app
```

`Scripts/build.sh` 在 Apple Silicon 上会自动交叉编译 x86_64 并用 `lipo` 合成 Universal 二进制（最低系统 macOS 13）。

其它脚本：

```bash
Scripts/build.sh --debug                  # 调试构建
swift Scripts/make-icon.swift             # 重新生成图标 → Resources/AppIcon.iconset
.build/debug/VitalsBar --preview /tmp/p  # 采样 9 秒后离屏渲染各页面 PNG（仅 debug 构建；Release 不含此入口）
VITALSBAR_TRACE=1 .build/release/VitalsBar   # 输出每个采样阶段耗时（ms）
```

要开机自启，请把 `VitalsBar.app` 拖到「应用程序」文件夹后再在设置中打开（底层使用 `SMAppService`）。

## 实现要点

- **数据采集**：CPU / 内存走 Mach `host_statistics`，内存口径对齐活动监视器的"已使用"；磁盘容量用 `statfs`，磁盘读写走 IOKit；接口流量用 `NET_RT_IFLIST2`（64 位计数，避免 4GB 回绕）。
- **常驻开销优化**：面板关闭时只采样系统级指标（CPU / 内存 / 磁盘 / 总网速），进程明细、应用归并和逐进程网速只在面板打开期间采集，关闭即停。
- **菜单栏视图**：纯 AppKit / CoreGraphics 自绘（图标预栅格化为 2x `CGImage` 缓存，文字用 CoreText `CTLine`）。SwiftUI `NSHostingView` 每次刷新都会触发布局与显示列表重算，双屏下约 2% CPU；自绘方案常驻约 0.8% 单核、内存约 30 MB。
- **进程 CPU / 内存**：当前用户进程用 `proc_pid_rusage`（准确、便宜）。macOS 15 不允许非 root 进程读取 root 进程的这些信息，而常驻 `top` 每次采样要 100ms+ CPU，所以 **root 进程只在面板打开期间**通过 `top -l 0` 流补充，面板关闭即停；同理 `top` 子进程本身会从排行里过滤掉。
- **进程网络**：`nettop -P -L 1 -x -J bytes_in,bytes_out -t external`，面板打开期间每 2 秒一次（约 20ms），按进程差分出速率。
- **Wi-Fi 名称 / 网关**：macOS 14+ 的 SCDynamicStore 需要"精确位置"权限才给 SSID，这里改用 `ipconfig getsummary`（每接口缓存 10 秒）。
- **图表**：`Canvas` 自绘，点数多于像素时按列聚合为 min/max 包络，保留尖峰。

## 隐私与数据

- 所有监控数据（CPU / 内存 / 磁盘 / 网速、接口 IP / MAC / 网关 / Wi-Fi 名称、进程名与路径等）只在本机内存中读取并显示，**不落盘、不上传、不联网、无遥测**。
- 唯一持久化内容是 `UserDefaults` 里的 6 个界面设置项（显示开关、百分比开关、刷新间隔）。
- 应用自身不发起任何网络请求；「关于」页的 3 个链接仅在用户点击后交给系统默认浏览器打开。
- 不需要位置、辅助功能等任何 TCC 权限即可运行。
- 分享截图或录屏时请注意界面中含 SSID、IP 地址与进程名。

## 安全

安全审查报告：[Docs/reports/security-review.md](Docs/reports/security-review.md)

下载 Release 安装包后请先核对页面标注的 SHA256 再安装。

## 已知限制

- root / 其他用户进程的 CPU 占用在面板打开约 2–4 秒后才有数据（`top` 的首个样本无效，第二个样本才有效）。
- 刚打开面板的前 1–2 秒应用排行的 CPU / 网络列可能为空或 0（等待首个有效采样）。
- 磁盘"已用"取系统盘 `/` 所在卷。
- 不需要任何权限即可运行；不访问位置、不申请辅助功能。

## 发布流程

1. **更新版本号**：修改 `Resources/Info.plist` 的 `CFBundleShortVersionString` / `CFBundleVersion`；UI 有变化时用 debug 预览重生成 `Docs/screenshots/`
2. **构建**：`./Scripts/build.sh`（产出 Universal 二进制 + Hardened Runtime 的 `dist/VitalsBar.app`）
3. **本机替换应用**：退出运行中的 VitalsBar，用 `dist/VitalsBar.app` 替换 `/Applications/VitalsBar.app` 里的旧版本，并从「应用程序」启动验证
4. **提交并推送代码**：`git add -A && git commit -m "..." && git push origin main`
5. **GitHub 发布新版本**：打包 `ditto -c -k --keepParent dist/VitalsBar.app dist/VitalsBar-vX.Y.Z.zip`，计算 SHA256，`gh release create vX.Y.Z dist/VitalsBar-vX.Y.Z.zip --title "VitalsBar vX.Y.Z" --target main`，说明中包含更新内容、截图、系统要求、安装步骤与 SHA256

> 说明：本仓库通过 SSH 推送（`git@github.com:KKDestiny/VitalsBar.git`）。

## License

[MIT](LICENSE)
