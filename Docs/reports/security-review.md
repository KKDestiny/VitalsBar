# VitalsBar 安全审查报告（第 3 版 · 全部可操作项修复 / 缓解后复审）

| 项目 | 内容 |
| --- | --- |
| 报告版本 | 第 3 版（F-01 与其余问题修复 / 缓解后复审） |
| 审查对象 | VitalsBar（原名 MonitorBar，v1.0.0 后更名；macOS 菜单栏系统监控小组件） |
| 代码版本 | `9de223f`（`main`）；相对 `v1.0.0`（`b5361eb`）新增：`34e3c1e` 关于页、`f346abc` F-01 修复、`9de223f` F-02 ~ F-07 修复与加固 |
| 应用版本 | 1.0.0（修复尚未发布为 Release；本地 `dist/` 已按 `9de223f` 重建，建议发布 v1.0.1） |
| 审查日期 | 首次 2026-12-26（`b5361eb`）；第 2 版复审 2026-12-26（`f2f3b89`）；第 3 版复审 2026-12-26（`9de223f`） |
| 审查范围 | `Sources/VitalsBar/**`（约 3,100 行 Swift）、`Scripts/`、`Resources/Info.plist`、`Package.swift`、README、GitHub 发布与签名方式 |
| 审查方法 | 威胁建模 + 逐文件手工审计 + 敏感 API 扫描 + 本地复现 / 回归验证 + 变更 diff 审查 + 构建产物核对（签名 / 架构 / 字符串扫描） |
| 结论 | **总体风险：低**。全部 7 项发现均已**修复或缓解**：5 项已修复（F-01、F-02、F-03、F-05、F-06），2 项为分发 / 系统层面的设计取舍并已部分缓解（F-04、F-07）；**无未修复的严重 / 高危 / 中危 / 低危问题** |

> 本文是静态代码审查结合本地构建 / 运行验证，未做动态插桩、ASan 或模糊测试。首版与第 2 版结论保留在第 5 节作为记录。

## 1. 摘要

VitalsBar 是一个以普通用户权限运行、无网络能力、无第三方依赖的菜单栏小工具。它通过 Mach / IOKit / sysctl 等系统接口采集指标，并调用 3 个固定的系统自带命令行工具（`top`、`nettop`、`ipconfig`）补充进程与 Wi-Fi 数据。

首版审查在 v1.0.0 中发现 1 项中危（F-01：IPv6 `sockaddr` 栈越界读取）与 2 项低危加固项（F-02、F-03）。经过两轮修复：

- **F-01** 已修复（`f346abc`）：`describe` 改为指针直传并按地址族校验 `sa_len`。
- **F-02** 已修复（`9de223f`）：子进程读取带超时；超时后 SIGTERM → 1 秒宽限 → SIGKILL → 关闭读端兜底；`TopStream.stop()` 同样增加 SIGKILL 升级。
- **F-03** 已修复（`9de223f`）：`top` 样本头要求完整列头签名；PID / CPU / 内存做范围校验；名称清理控制字符并截断；`nettop` 改为从行尾取数值列，兼容进程名含逗号。
- **F-05** 已修复（`9de223f`）：`--preview` 入口与 `PreviewRunner` 用 `#if DEBUG` 包裹，Release 二进制中已不存在。
- **F-06** 已修复（`9de223f`）：README 新增「隐私与数据」章节。
- **F-04 / F-07 部分缓解**（`9de223f`）：签名启用 **Hardened Runtime**（`flags=0x10002(adhoc,runtime)`）；README 增加先核对 SHA256 的提示。ad-hoc 签名、未公证、无 Developer ID 与未启用 App Sandbox 属于分发 / 系统层面的设计取舍（分别受 Apple 开发者账号与系统工具调用限制）。
- 可靠性观察（8.2 节）3 项一并处理完毕。

当前整体攻击面很小：无远程可利用漏洞、无命令注入、无凭据泄露、无数据外发。

## 2. 发现状态总览

| ID | 级别 | 标题 | 位置 | 当前状态 |
| --- | --- | --- | --- | --- |
| F-01 | **中** | IPv6 地址解析栈越界读取 | `InterfaceReader.swift:204-217`（调用点 `:173`, `:177`） | ✅ **已修复并复审通过**（`f346abc`） |
| F-02 | 低 | 外部命令超时仅 SIGTERM，无强制终止兜底 | `Shell.swift:30-51`、`TopStream.swift:59-67` | ✅ **已修复**（`9de223f`） |
| F-03 | 低 | `top` / `nettop` 文本输出解析未防伪造与特殊字符 | `TopStream.swift:86-98`、`:113-122`、`NetTop.swift:20-30` | ✅ **已修复**（`9de223f`） |
| F-04 | 信息 | 分发为 ad-hoc 签名、未公证，无内置校验 | `Resources/Info.plist`、`Scripts/build.sh:42` | ◐ **部分缓解**（Hardened Runtime + SHA256 提示）；Developer ID / 公证需 Apple 账号 |
| F-05 | 信息 | 发布二进制保留 `--preview <dir>` 调试入口 | `main.swift:3-9`、`Preview.swift:1` | ✅ **已修复**（Release 构建已剔除，`9de223f`） |
| F-06 | 信息 | 采集本机信息，仅本地展示 | `README.md:66-72` | ✅ **已修复**（README 隐私与数据说明，`9de223f`） |
| F-07 | 信息 | 无 App Sandbox / Hardened Runtime | `Scripts/build.sh:42` | ◐ **部分缓解**（Hardened Runtime 已启用；App Sandbox 因系统工具调用不适用） |

级别定义：**中** = 可实际触发的内存安全或功能缺陷，但无特权边界跨越；**低** = 健壮性 / 完整性加固项；**信息** = 设计取舍、最佳实践或需告知事项。

## 3. 本次（第 3 版）修复详情与验证

### 3.1 F-02：外部命令超时强制终止

- `Core/Shell.swift:7-56`：管道改由 `readabilityHandler` + `DispatchSemaphore` 读取（`availableData` 为空即 EOF），主线程不再无超时阻塞在 `readDataToEndOfFile()`。
- 超时策略（`Shell.swift:43-51`）：等待 `timeout` → 未结束则 `terminate()`（SIGTERM）→ 宽限 1 秒 → 仍未结束则 `kill(pid, SIGKILL)` → 解除 `readabilityHandler` 并关闭读端 → `waitUntilExit()` 回收。
- `Core/TopStream.swift:59-67`：`stop()` 终止 `top` 后同样安排 1 秒后 SIGKILL（`process.isRunning` 为真才杀，避免误杀已退出进程）。
- **单测验证**（独立编译 `Shell.swift` 实测）：

```text
normal echo          0.07s  out=hello
timeout sleep 10     1.07s  out=                      ← 超时后 SIGTERM 退出
timeout partial out  1.07s  out=hi                    ← 已读到的部分输出保留
timeout ignores TERM 2.07s  out=armed                 ← 忽略 SIGTERM 时 SIGKILL 兜底
```

### 3.2 F-03：`top` / `nettop` 输出解析加固

- `Core/TopStream.swift:86`：样本头必须同时包含 `PID`、`%CPU`、`MEM`、`COMMAND` 四个列头特征才触发 `flush()`，命令行里伪造的 `PID ...` 行不再改变样本节奏。
- `Core/TopStream.swift:94-96`：PID 限定 `0...999_999`；CPU 需为有限数且 `0...核数×100`；内存需为有限数且 `0...2×物理内存`，越界行直接丢弃。
- `Core/TopStream.swift:113-122`：进程名/命令行经 `sanitize` 移除控制字符（`< 0x20` 与 `0x7F`）并截断到 128 字符。
- `Core/NetTop.swift:20-30`：CSV 改为从末尾取 `bytes_in` / `bytes_out` 两列，其余部分再解析 `name.pid`，进程名含逗号时不再错位；PID 同样限定 `0...999_999`，数值解析失败即跳过。
- **回归验证**：debug 预览 17 张截图生成正常；进程排行（top 流）与逐进程网速排行（nettop 流）均正常显示数据。

### 3.3 F-05：Release 构建剔除 `--preview` 入口

- `main.swift:3-9`：`--preview` 参数分派包在 `#if DEBUG` 中。
- `App/Preview.swift:1` 起：整个 `PreviewRunner` 包在 `#if DEBUG` 中。
- `Scripts/build.sh` 的 Release 构建为 `swift build -c release`（不定义 `DEBUG`），入口与 15+2 张预览渲染代码均不参与编译。
- **验证**：Release 二进制字符串扫描 `--preview` = 0 处、`PreviewRunner` = 0 处；debug 构建 `--preview` 仍可用（README 已注明仅 debug 构建）。

### 3.4 F-04 / F-07：Hardened Runtime 与分发说明

- `Scripts/build.sh:42`：`codesign --force --options runtime --sign - "$APP"`，ad-hoc 签名同时启用 Hardened Runtime。
- **验证**：`codesign -dv dist/VitalsBar.app` → `flags=0x10002(adhoc,runtime)`；`codesign --verify --deep --strict` 通过；应用启动、面板打开 / 关闭、`top` 子进程启停均正常。
- README「安全」节（`README.md:74-78`）提示下载后先核对 Release 页面标注的 SHA256。
- **残余（设计取舍）**：无 Developer ID 签名与 Apple 公证（需付费开发者账号）；未启用 App Sandbox（需调用 `top` / `nettop` / `ipconfig` 及 IOKit、SCDynamicStore，沙盒下不可行）。应用无网络 / 富文本 / 脚本执行等高风险输入面，实际风险低。

### 3.5 F-06 与可靠性观察

- `README.md:66-72` 新增「隐私与数据」：数据仅本地内存展示、不落盘 / 不上传 / 不联网 / 无遥测；仅 `UserDefaults` 6 个设置项持久化；「关于」页 3 个链接仅在点击后交给默认浏览器；无需 TCC 权限；截图分享提醒。
- `App/Settings.swift`：回滚路径加 `syncing` 标记（`:15`、`:56-63`），异步把 `launchAtLogin` 改回实际状态时不再触发 `didSet` 重复调用 `SMAppService`，消除潜在循环；值未变化时直接返回。
- `App/AppDelegate.swift`：保存唤醒通知 observer token（`wakeObserver`），`applicationWillTerminate` 中移除。
- `TopStream` 的 `readabilityHandler` 已在 `stop()` 中解绑（`:60`）。

## 4. 威胁模型与攻击面（当前状态）

**运行环境**：单用户桌面会话，应用继承登录用户权限；`LSUIElement = true`，无特权辅助进程、无 entitlement、无 TCC 权限申请；ad-hoc 签名 + Hardened Runtime。

| 潜在攻击面 | 说明 | 审查结论 |
| --- | --- | --- |
| 命令行参数 / 环境变量 | `--preview <dir>`（仅 debug）、`VITALSBAR_TRACE`（仅写 stderr） | F-05 已修复；`VITALSBAR_TRACE` 影响可忽略 |
| 外部命令及其输出 | `top`、`nettop`、`ipconfig` 的标准输出 | F-02、F-03 已修复：超时强制终止；输出解析有格式 / 范围 / 字符清洗 |
| 内核 / 系统 C 接口解析 | `NET_RT_IFLIST2`、`getifaddrs`、`proc_*`、Mach、IOKit | F-01 已修复；其余边界校验正确 |
| 本机其他进程数据 | 进程路径、名称、命令行、`.app` 路径、图标 | 仅界面展示；名称已清洗截断 |
| 配置存储 | `UserDefaults`（`app.vitalsbar.VitalsBar`） | 仅布尔开关与白名单内整数，低风险 |
| 外部链接 | 「关于」页 3 个硬编码 HTTPS 链接 | 通过：仅用户点击后交给默认浏览器，应用自身不发请求 |
| 分发 / 供应链 | GitHub Release、ad-hoc + Hardened Runtime、零第三方包 | F-04 / F-07 已部分缓解，残余为设计取舍 |

**不在攻击面内**：无网络监听、无出站网络请求、无 WebView、无 AppleScript、无自更新、无文件下载解压、无 shell 字符串拼接。

## 5. 发现详情（含修复记录）

### F-01 [中 · 已修复] IPv6 地址解析栈越界读取（CWE-125）

**原始位置（修复前）**：`InterfaceReader.swift:201-206`，调用点 `:173`、`:177`

```swift
// 修复前（首版审查所见，已移除）
private static func describe(_ sockaddr: sockaddr) -> String? {
    var addr = sockaddr
    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
    let rc = getnameinfo(&addr, socklen_t(addr.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
    return rc == 0 ? String(cString: host) : nil
}
```

**根因**：入参是通用的 `sockaddr`（16 字节）**按值拷贝**。IPv6 的 `sockaddr_in6` 是 28 字节，拷贝截断后 12 字节，随后把 `sa_len = 28` 传给 `getnameinfo`，后者从 16 字节局部变量继续向后读 12 字节 → 栈越界读取（未定义行为）。

**首版复现**：

```text
lo0  describe(值拷贝)=::d200:2582:d78b:7aa8  describe(指针直传)=::1
lo0  describe(值拷贝)=nil                    describe(指针直传)=fe80::1%lo0
en1  describe(值拷贝)=nil                    describe(指针直传)=fe80::82b:66cb:324e:7e39%en1
ifconfig 真值: ::1 / fe80::1%lo0 / fe80::82b:66cb:324e:7e39%en1
```

**修复（`f346abc`，`InterfaceReader.swift:204-217`）**：

```swift
private static func describe(_ raw: UnsafePointer<sockaddr>) -> String? {
    let family = Int32(raw.pointee.sa_family)
    let expected: Int
    switch family {
    case AF_INET: expected = MemoryLayout<sockaddr_in>.size
    case AF_INET6: expected = MemoryLayout<sockaddr_in6>.size
    default: return nil
    }
    guard Int(raw.pointee.sa_len) >= expected else { return nil }
    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
    let rc = getnameinfo(raw, socklen_t(raw.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
    return rc == 0 ? String(cString: host) : nil
}
```

**修复后验证**：网络页 Wi-Fi 接口显示 `fe80::82b:66cb:324e:7e39%en1`，与 `ifconfig en1` 一致；`lo0` 的 `::1` / `fe80::1%lo0` 解析正常（见 [修复后的网络页截图](../screenshots/preview-network.png)）。无其他 `sockaddr` 值拷贝残留。

### F-02 [低 · 已修复] 外部命令超时仅发送 SIGTERM

**原问题位置**：`Shell.swift:23-30`、`TopStream.swift:53-61`（v1.0.0）

原实现超时只调用 `terminate()` 且同步阻塞在 `readDataToEndOfFile()` 上，子进程不退出会阻塞采样队列。修复代码与单测结果见 3.1 节。

### F-03 [低 · 已修复] `top` / `nettop` 文本输出解析

**原问题位置**：`TopStream.swift:63-97`、`NetTop.swift:20-26`（v1.0.0）

原实现可被同用户进程用名称中的换行 / 逗号 / 异常数值影响显示；修复代码与回归验证见 3.2 节。

### F-04 [信息 · 部分缓解] 分发链路：ad-hoc 签名、未公证

- 现状：`Signature=adhoc`、`TeamIdentifier=not set`、`flags=0x10002(adhoc,runtime)`；无 Apple 公证与 Developer ID。
- 已做缓解：启用 Hardened Runtime（`9de223f`）；README 提示先核对 Release 页面 SHA256；Release 说明附 SHA256；源码公开可自行构建；无自动更新组件（不存在更新链路被劫持的问题）。
- 残余建议：条件允许时使用 Developer ID 签名 + 公证；若未来增加更新机制，须做签名校验。

### F-05 [信息 · 已修复] 发布二进制保留 `--preview <dir>`

**原问题位置**：`main.swift:3-5`、`Preview.swift:28-41`、`Preview.swift:67-68`（v1.0.0）

已由 `#if DEBUG` 包裹，Release 二进制字符串扫描确认无 `--preview` / `PreviewRunner`（3.3 节）。

### F-06 [信息 · 已修复] 本地数据采集与隐私

应用在内存中读取并展示：CPU / 内存 / 磁盘 / 网速、接口名与 IPv4/IPv6/MAC/网关/Wi-Fi SSID、进程名、可执行路径与命令行（来自 `top`）、每进程 CPU / 内存 / 网络流量。

- **持久化**：仅 `UserDefaults` 中 6 个设置项（布尔开关 + 刷新间隔），无其他落盘；无日志文件。
- **外发**：无 `URLSession` / `CFNetwork` / `NWConnection` / `socket(` / WebKit 等网络能力 → 无遥测、无联网；「关于」页 3 个硬编码链接仅在用户点击时交给默认浏览器打开。
- **权限**：不需要位置 / 辅助功能权限；SSID 通过 `ipconfig getsummary` 读取（本机 macOS 15 实测无需"精确位置"）。
- **文档**：README 新增「隐私与数据」章节（`README.md:66-72`）。

### F-07 [信息 · 部分缓解] App Sandbox / Hardened Runtime

- 已启用 Hardened Runtime（`build.sh:42`，`flags=0x10002(adhoc,runtime)`），应用启动 / 面板 / 子进程功能验证正常。
- 未启用 App Sandbox：需要调用 `top` / `nettop` / `ipconfig` 并读取 IOKit、SCDynamicStore 等系统接口，沙盒下不可行，属合理取舍。
- 残余：应用继承登录用户完整权限；当前无网络 / 富文本 / 脚本执行等高风险输入面，实际风险低。

## 6. 逐文件审查清单（当前 HEAD）

| 文件 | 职责 | 审查要点 | 结果 |
| --- | --- | --- | --- |
| `Core/SystemReader.swift` | CPU/内存/磁盘/网络采集 | `NET_RT_IFLIST2` 边界与长度校验；Mach/IOKit 调用 | 通过（`:188-201` msglen、`if_msghdr2` 大小与缓冲边界校验；`if_indextoname` 固定 17 字节缓冲） |
| `Core/InterfaceReader.swift` | 接口地址/MAC/SSID/网关 | `getifaddrs`、`sockaddr_dl`、`getnameinfo` | **通过（F-01 已修复）**：`describe` 指针直传 + 地址族 / `sa_len` 校验（`:204-217`）；`sockaddr_dl` 按 `sdl_len` 校验（`:182-193`） |
| `Core/Processes.swift` | 当前用户进程 CPU/内存、应用归并 | `proc_listpids` / `proc_pidpath` 4096 缓冲 / `rusage` 结构 | 通过；只读同用户进程，失败即跳过 |
| `Core/MetricsCenter.swift` | 采样调度与发布 | 线程模型、数据流、调试输出 | 通过；后台串行队列 → 主线程发布；trace 默认关闭（`:140-147`） |
| `Core/TopStream.swift` | `top` 流解析 | 子进程调用、解析边界、字符清洗、缓冲上限 | **通过（F-02/F-03 已修复）**：样本头签名 / PID / CPU / 内存校验（`:86-96`）、`sanitize`（`:113-122`）、行缓冲 1 MB（`:76`）、`stop()` SIGKILL 升级（`:59-67`） |
| `Core/NetTop.swift` | `nettop` CSV 解析 | 文本解析、数值边界 | **通过（F-03 已修复）**：从行尾取数值列、逗号安全、PID 范围（`:20-30`） |
| `Core/Shell.swift` | 外部命令执行 | 是否经过 shell、参数构造、超时 | **通过（F-02 已修复）**：`Process` + 固定绝对路径，无 `/bin/sh`/拼接；readabilityHandler + 超时 → SIGTERM → SIGKILL → 关读端（`:30-51`） |
| `Core/Formatting.swift` | 数值格式化 | 无外部输入风险 | 通过 |
| `Core/History.swift` | 采样环形缓冲 | 容量有界（4000 点） | 通过 |
| `App/Settings.swift` | 设置持久化、登录项 | 输入白名单、`SMAppService`、回滚守卫 | 通过（刷新间隔白名单 `:28-29`；回滚循环已消除 `syncing`） |
| `App/StatusBarController.swift` | 状态栏、弹窗、关于窗口 | 右键菜单、事件处理、窗口复用 | 通过 |
| `App/AppDelegate.swift` | 生命周期、唤醒通知 | 通知回调、observer 生命周期 | 通过（observer token 已保存并在退出时移除） |
| `App/PopoverState.swift` | UI 状态与枚举 | 无风险 | 通过 |
| `App/Preview.swift` | 调试预览渲染（`#if DEBUG`） | 仅 debug 构建存在 | 通过（F-05 已修复） |
| `main.swift` | 入口 / 参数分派 | `--preview` 仅 debug | 通过（F-05 已修复） |
| `UI/AboutView.swift` | 「关于」页面 | 静态文案 + 3 个硬编码 HTTPS 链接 | 通过：无用户输入、无网络请求、无文件写操作 |
| `UI/MenuBarView.swift` | 菜单栏 AppKit/CoreText 自绘 | 图标栅格化、文本绘制、AX（含 showMenu） | 通过；无网络/文件/命令执行 |
| `UI/OverviewView.swift` | 概览页 | 图表坐标计算、文本展示 | 通过 |
| `UI/NetworkView.swift` | 网络页 | 地址/SSID 展示、文本选择 | 通过 |
| `UI/ProcessesView.swift` | 应用排行页 | 展示、排序 | 通过 |
| `UI/SettingsView.swift` | 设置页 | 开关、退出按钮 | 通过 |
| `UI/PopoverRootView.swift` | 面板容器 | 页签切换 | 通过 |
| `UI/Chart.swift` | Canvas 折线图 | 数组索引、聚合 | 通过（索引按 `min(count)` 约束） |
| `UI/Components.swift` | 进度条/图标缓存 | `NSWorkspace.icon(forFile:)` 加载进程路径图标 | 通过（只在主线程、缓存有界） |
| `UI/Theme.swift` | 主题色 | 无风险 | 通过 |
| `Resources/Info.plist` | 应用元数据 | `LSUIElement=true`、无 `*UsageDescription` | 见 F-04、F-07 |
| `Package.swift` | 包定义 | 第三方依赖 | 通过：**零依赖** |
| `Scripts/build.sh` | 构建打包 | `rm -rf` 目标固定、无外部输入、Hardened Runtime 签名 | 通过（`:42` `--options runtime`） |
| `Scripts/make-icon.swift` | 图标生成（开发脚本） | 输出目录来自参数 | 通过（开发工具，不随应用运行） |

## 7. 加固建议跟踪

| 优先级 | 建议 | 状态 |
| --- | --- | --- |
| P0 | 修复 `describe` 指针传参并按地址族校验长度 | ✅ 已完成（`f346abc`） |
| P1 | 看门狗升级为 SIGTERM → 宽限 → SIGKILL；管道读取设置超时 | ✅ 已完成（`9de223f`，单测通过） |
| P2 | 加固 `top` / `nettop` 文本解析：清洗控制字符、数值范围校验、严格行格式 | ✅ 已完成（`9de223f`） |
| P3 | 发布说明强调 SHA256；Developer ID 签名 + 公证 | ◐ 已做：Hardened Runtime + README 提示；未做：Developer ID / 公证（需 Apple 开发者账号） |
| P4 | Release 构建剔除 `--preview` 入口 | ✅ 已完成（`9de223f`，二进制扫描确认） |
| P5 | README 增加「隐私与数据」小节 | ✅ 已完成（`9de223f`） |
| 附加 | 启用 Hardened Runtime；修复回滚循环 / observer 泄漏 | ✅ 已完成（`9de223f`） |

## 8. 已确认的安全实践与可靠性观察

### 8.1 正面控制

1. **无命令注入面**：所有子进程均为 `Process` + 固定绝对路径（`/usr/bin/top`、`/usr/bin/nettop`、`/usr/sbin/ipconfig`），参数为常量或内核接口名；不使用 `/bin/sh`、不做命令字符串拼接、无 `eval` / AppleScript。
2. **无网络能力**：敏感 API 扫描在 `Sources/VitalsBar` 中无真实命中；应用自身不发起任何网络请求（唯一外部跳转为「关于」页用户点击的硬编码链接，交给系统默认浏览器）。
3. **零第三方依赖**：`Package.swift` 无 `dependencies`，不存在依赖投毒面。
4. **边界校验**：`NET_RT_IFLIST2`（`SystemReader.swift:188-201`）、`sockaddr_dl`（`InterfaceReader.swift:182-193`）、`getnameinfo` 输入（`InterfaceReader.swift:204-217`）、`top` / `nettop` 解析校验（`TopStream.swift:86-96`、`NetTop.swift:20-30`）、行缓冲 1 MB 上限（`TopStream.swift:76`）、子进程读取超时（`Shell.swift:43-51`）。
5. **最小权限**：`LSUIElement`、无 entitlement、无 TCC 权限申请、无特权 helper；root 进程指标通过在普通用户权限下运行 `top` 获得。
6. **构建加固**：ad-hoc 签名启用 Hardened Runtime；Release 构建不含调试预览入口。
7. **配置与文档**：刷新间隔白名单 `[1, 2, 3, 5]`（`Settings.swift:28-29`）；README 含「隐私与数据」「安全」章节；无密钥/凭据入库。

### 8.2 可靠性观察（均已处理）

- `Settings.setLaunchAtLogin` 回滚循环风险 → 已加 `syncing` 守卫（`9de223f`）。
- `AppDelegate` 唤醒通知 observer 未注销 → 已保存 token 并在退出时移除（`9de223f`）。
- `TopStream` `readabilityHandler` 解绑 → `stop()` 已处理（`:60`）。

## 9. 附录：验证记录

- 代码提交链：`b5361eb`（tag `v1.0.0`）→ `65792fd`（docs 目录整理 + 首版报告）→ `34e3c1e`（关于页）→ `f346abc`（F-01 修复）→ `ff1af9b`（第 2 版报告）→ `9de223f`（F-02 ~ F-07 修复与加固）。
- 本次变更 diff：`git show --stat 9de223f` → 9 个文件，+113 / -26 行（`Shell`、`TopStream`、`NetTop`、`main`、`Preview`、`Settings`、`AppDelegate`、`build.sh`、`README`）。
- 敏感 API 扫描：`URLSession` / `CFNetwork` / `NWConnection` / `socket(` / `WKWebView` / `osascript` / `/bin/sh` / `eval` / `popen` 等无真实命中（仅 `.font(.system(` 字面误报）。
- `Shell` 超时单测：见 3.1 节输出（正常 0.07s；超时 1.07s；部分输出保留；忽略 SIGTERM 2.07s 强制结束）。
- 构建与签名：`./Scripts/build.sh` → Universal `x86_64 arm64`；`codesign -dv` → `flags=0x10002(adhoc,runtime)`；`codesign --verify --deep --strict` 通过。
- Release 二进制扫描：`strings | grep -c -- '--preview'` = 0；`grep -c PreviewRunner` = 0。
- 功能回归：debug 预览 17 张截图正常（含 top / nettop 解析数据）；Release 应用启动正常，面板打开时 `top` 子进程 = 1、关闭后 = 0，Hardened Runtime 下运行稳定。
- F-01 修复验证（`f346abc`）：网络页 Wi-Fi IPv6 `fe80::82b:66cb:324e:7e39%en1` 与 `ifconfig en1` 一致；`lo0` 的 `::1` / `fe80::1%lo0` 解析正常。
- 发布状态：GitHub Release `v1.0.0` 资产仍为修复前构建（SHA256 `5311eec9…d1be17`）；本地 `dist/` 已按 `9de223f` 重建（Universal + Hardened Runtime）。建议以 v1.0.1 发布。

---

*报告结束（第 3 版）。全部发现已关闭或列为设计取舍，后续新增功能建议沿用本报告的审查清单。*
