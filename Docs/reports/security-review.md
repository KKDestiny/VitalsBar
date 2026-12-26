# MonitorBar 安全审查报告

| 项目 | 内容 |
| --- | --- |
| 审查对象 | MonitorBar v1.0.0（macOS 菜单栏系统监控小组件） |
| 代码版本 | `b5361eb`（tag `v1.0.0`，分支 `main`） |
| 审查日期 | 2026-12-26 |
| 审查范围 | `Sources/MonitorBar/**`（约 2,900 行 Swift）、`Scripts/`、`Resources/Info.plist`、`Package.swift`、GitHub 发布与签名方式 |
| 审查方法 | 威胁建模 + 逐文件手工审计（数据流、C 互操作与内存安全、子进程调用、外部输出解析、权限与隐私、供应链与分发）+ 敏感 API 扫描 + 本地复现验证 |
| 结论 | **总体风险：低**。无严重 / 高危问题；发现 **1 项中危**（栈越界读取，已本地复现并已修复）、**2 项低危加固项**、**4 项信息 / 设计取舍项** |

> 本文是静态代码审查，审查阶段未修改应用源代码，也未做动态插桩、ASan 或模糊测试；审查后已按 P0 建议修复 F-01（commit `f346abc`）。修复建议见第 6 节。

## 1. 摘要

MonitorBar 是一个以普通用户权限运行、无网络能力、无第三方依赖的菜单栏小工具。它通过 Mach / IOKit / sysctl 等系统接口采集指标，并调用 3 个固定的系统自带命令行工具（`top`、`nettop`、`ipconfig`）补充进程与 Wi-Fi 数据。

整体攻击面很小，未发现远程可利用漏洞、命令注入、凭据泄露或数据外发。主要问题是 `InterfaceReader.describe` 对 IPv6 `sockaddr` 的值拷贝不完整，导致 `getnameinfo` 读取 12 字节栈越界（可稳定复现的 CWE-125 内存安全缺陷），并直接造成 IPv6 地址显示为垃圾值或丢失。**该项已修复**（commit `f346abc`，见 4.1 节）；其余为低风险加固项。

## 2. 威胁模型与攻击面

**运行环境**：单用户桌面会话，应用继承登录用户权限；`LSUIElement = true`，无特权辅助进程、无 entitlement、无 TCC 权限申请；ad-hoc 签名分发。

| 潜在攻击面 | 说明 | 审查结论 |
| --- | --- | --- |
| 命令行参数 / 环境变量 | `--preview <dir>`、`MONITORBAR_TRACE` | 见 F-05；`MONITORBAR_TRACE` 仅写 stderr，影响可忽略 |
| 外部命令及其输出 | `top`、`nettop`、`ipconfig` 的标准输出 | 见 F-02、F-03；可被本机同用户进程轻度影响显示，无代码执行 |
| 内核 / 系统 C 接口解析 | `NET_RT_IFLIST2`、`getifaddrs`、`proc_*`、Mach、IOKit | F-01 已修复；其余边界校验正确 |
| 本机其他进程数据 | 进程路径、名称、命令行、`.app` 路径、图标 | 见 F-03、F-06；仅界面展示 |
| 配置存储 | `UserDefaults`（`app.monitorbar.MonitorBar`） | 仅布尔开关与白名单内整数，低风险 |
| 分发 / 供应链 | GitHub Release、ad-hoc 签名、无第三方包 | 见 F-04、F-07 |

**不在攻击面内**：无网络监听、无出站网络请求、无 WebView、无 AppleScript、无自更新、无文件下载解压、无 shell 字符串拼接。

## 3. 发现总览

| ID | 级别 | 标题 | 位置 | 状态 |
| --- | --- | --- | --- | --- |
| F-01 | **中** | IPv6 地址解析栈越界读取，IPv6 显示错误 | `InterfaceReader.swift:201-206`（调用点 `:173`, `:177`） | **已修复**（`f346abc`） |
| F-02 | 低 | 外部命令超时仅 SIGTERM，无强制终止兜底 | `Shell.swift:23-30`、`TopStream.swift:53-61` | 建议加固 |
| F-03 | 低 | `top` / `nettop` 文本输出解析未防伪造与特殊字符 | `TopStream.swift:63-97`、`NetTop.swift:20-26` | 建议加固 |
| F-04 | 信息 | 分发为 ad-hoc 签名、未公证，无内置校验/更新机制 | `Resources/Info.plist`、发布流程 | 设计取舍，建议补充说明 |
| F-05 | 信息 | 发布二进制保留 `--preview <dir>` 调试入口 | `main.swift:3-5`、`Preview.swift:28-41` | 可接受，建议发布构建剔除 |
| F-06 | 信息 | 采集 SSID / IP / MAC / 进程等本机信息，仅本地展示 | 全局 | 通过（附隐私说明建议） |
| F-07 | 信息 | 无 App Sandbox / Hardened Runtime，继承用户权限 | 构建与签名配置 | 设计取舍 |

级别定义：**中** = 可实际触发的内存安全或功能缺陷，但无特权边界跨越；**低** = 健壮性 / 完整性加固项；**信息** = 设计取舍、最佳实践或需告知事项。

## 4. 发现详情

### F-01 [中] IPv6 地址解析栈越界读取（CWE-125）

**位置**：`Sources/MonitorBar/Core/InterfaceReader.swift:201-206`，调用点 `:173`（AF_INET）、`:177`（AF_INET6）

```swift
private static func describe(_ sockaddr: sockaddr) -> String? {
    var addr = sockaddr
    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
    let rc = getnameinfo(&addr, socklen_t(addr.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
    return rc == 0 ? String(cString: host) : nil
}
```

**根因**：入参是通用的 `sockaddr`（16 字节）**按值拷贝**。对 IPv4 `sockaddr_in`（16 字节）没问题；但 IPv6 的 `sockaddr_in6` 是 **28 字节**。拷贝时只保留前 16 字节，随后把 `sa_len = 28` 传给 `getnameinfo`，后者会从 16 字节的局部变量 `addr` 继续向后读取 12 字节 → 栈缓冲区越界读取（未定义行为）。

**复现**（独立程序复刻同一实现，与 `ifconfig` 真值对照）：

```text
lo0  describe(值拷贝)=::d200:2582:d78b:7aa8  describe(指针直传)=::1
lo0  describe(值拷贝)=nil                    describe(指针直传)=fe80::1%lo0
en1  describe(值拷贝)=nil                    describe(指针直传)=fe80::82b:66cb:324e:7e39%en1
ifconfig 真值: ::1 / fe80::1%lo0 / fe80::82b:66cb:324e:7e39%en1
```

界面表现（修复前）：Wi-Fi 接口的 IPv6 行缺失（`getnameinfo` 返回失败）；开发过程中亦见过 `lo0` 显示为垃圾值 `::7069:b802:100:0`（应为 `::1`）。

**影响**：
- 功能缺陷：几乎所有 IPv6 地址显示错误或丢失（含 "网络" 页与 "已连接" 判定中的 IPv6 部分）。
- 内存安全：越界读取 12 字节栈数据（`getnameinfo(NI_NUMERICHOST)` 可能将其格式化进制文本显示在界面）；读取范围仅限本进程栈，不会泄露给远程，未见直接代码执行路径，但属于真实的 UB，栈布局变化时可能崩溃。

**评级理由**：可稳定复现的内存安全错误；无特权边界、无远程输入，因此定为中危。

**修复建议**（直接传原始指针，不做值拷贝；可顺便按 family 校验长度）：

```swift
private static func describe(_ raw: UnsafePointer<sockaddr>) -> String? {
    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
    let rc = getnameinfo(raw, socklen_t(raw.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
    return rc == 0 ? String(cString: host) : nil
}
// 调用点：Self.describe(raw)（raw 已是 UnsafePointer<sockaddr>）
```

**修复状态**：已修复（commit `f346abc`，2026-12-26）。`describe` 改为直接接收 `UnsafePointer<sockaddr>` 并按地址族校验 `sa_len`；修复后 `lo0` 显示 `::1` / `fe80::1%lo0`，`en1` 显示 `fe80::82b:66cb:324e:7e39%en1`，与 `ifconfig` 一致（见 [修复后的网络页截图](../screenshots/preview-network.png)）。

### F-02 [低] 外部命令超时仅发送 SIGTERM，缺少强制终止兜底

**位置**：`Shell.swift:23-30`、`TopStream.swift:53-61`

`Shell.run` 启动的看门狗在超时后只调用 `process.terminate()`（SIGTERM），随后主线程仍在 `readDataToEndOfFile()` 上无超时阻塞。如果子进程未退出（忽略 SIGTERM、卡在不可中断状态），采样串行队列会永久阻塞，全部指标停止刷新。

**修复建议**：超时后先 `terminate()`，短暂宽限（如 1 秒）后 `kill(pid, SIGKILL)`；读管道改由 readabilityHandler + 超时计时器驱动，避免无界阻塞。

### F-03 [低] `top` / `nettop` 文本输出解析未防伪造与特殊字符

**位置**：`TopStream.swift:63-97`、`NetTop.swift:20-26`

- `TopStream` 按行解析；以 `PID` 开头即视为新样本头并 `flush()`。同用户的任意进程可通过命令行/进程名影响 `top` 输出内容（例如嵌入换行/空格/伪造的 `PID ...` 行、超大数值），从而污染排行数据或改变样本节奏。root 进程的行为不受普通用户控制。
- `NetTopReader` 以 `,` 切分 CSV，进程名含逗号时该行被丢弃（完整性问题）。
- 影响仅限本机界面显示（排行数值/名称失真、伪造条目），不涉及代码执行或权限提升——同用户进程本来就能做任何用户能做到的事。

**修复建议**：对名称清理控制字符并截断长度；对数值做范围校验（CPU 0–100×核数、内存 ≤ 物理内存）；忽略越界行；在 `TopStream` 中要求行首 PID 为合法数字且样本头格式完整后再 `flush()`。

### F-04 [信息] 分发链路：ad-hoc 签名、未公证、无内置校验

**位置**：`Resources/Info.plist`、GitHub Release 流程

- `codesign` 信息：`Signature=adhoc`、`flags=0x2(adhoc)`、`TeamIdentifier=not set`；未做 Apple 公证；无 Hardened Runtime。
- README / Release 说明引导用户在 Gatekeeper 拦截时右键打开或 `xattr -dr com.apple.quarantine`，降低了用户对来源校验的警惕。
- 已做的缓解：Release 说明附 SHA256；源码公开可自行构建；无自动更新组件（也意味着不存在更新链路被劫持的问题）。

**建议**：若持续分发，考虑 Developer ID 签名 + 公证；在文档中强调先核对 SHA256 再绕过 quarantine；后续如新增更新机制，务必做签名校验。

### F-05 [信息] 发布二进制保留调试入口 `--preview <dir>`

**位置**：`main.swift:3-5`、`Preview.swift:28-41`、`Preview.swift:67-68`

带 `--preview <dir>` 启动时会在任意指定目录创建文件夹并写入 15 张界面截图 PNG（截图包含本机 SSID、IP、进程名等界面内容）。触发前提是本机用户显式带参启动二进制，不构成跨权限边界（同用户进程本可直接读取这些信息）。建议用 `#if DEBUG` 包裹或改为环境变量启用，从 Release 构建中剔除。

### F-06 [信息] 本地数据采集与隐私

应用在内存中读取并展示：CPU / 内存 / 磁盘 / 网速、接口名与 IPv4/IPv6/MAC/网关/Wi-Fi SSID、进程名、可执行路径与命令行（来自 `top`）、每进程 CPU / 内存 / 网络流量。

- **持久化**：仅 `UserDefaults` 中 6 个设置项（布尔开关 + 刷新间隔），无其他落盘；无日志文件。
- **外发**：全仓库未发现 `URLSession`、`CFNetwork`、`NWConnection`、`socket(`、WebKit 等网络或嵌入能力 → 无遥测、无联网。
- **权限**：不需要位置/辅助功能权限；SSID 通过 `ipconfig getsummary` 读取（本机 macOS 15 实测无需"精确位置"），属于系统行为差异，需知悉。
- **建议**：README 增加隐私说明（数据仅本地展示、不落盘、不联网）；截图/录屏分享时注意界面含 SSID/IP/进程名。

### F-07 [信息] 无 App Sandbox / Hardened Runtime

无 entitlement、无沙盒、无 Hardened Runtime，应用以登录用户完整权限运行。鉴于其需要调用 `top` / `nettop` / `ipconfig` 并读取 IOKit、SCDynamicStore 等系统接口，启用沙盒会显著限制功能，属合理取舍；但需知悉一旦应用被攻破（如未来引入解析外部数据的代码），影响面即用户级。当前代码无网络/富文本/脚本执行等高风险输入面，实际风险低。

## 5. 逐文件审查清单

| 文件 | 职责 | 审查要点 | 结果 |
| --- | --- | --- | --- |
| `Core/SystemReader.swift` | CPU/内存/磁盘/网络采集 | `NET_RT_IFLIST2` 解析的边界与长度校验；Mach/IOKit 调用 | 通过（`:188-201` 有 msglen、`if_msghdr2` 大小与缓冲边界校验；`if_indextoname` 固定 17 字节缓冲） |
| `Core/InterfaceReader.swift` | 接口地址/MAC/SSID/网关 | `getifaddrs`、`sockaddr_dl` 变长结构、`getnameinfo` | **见 F-01**；`sockaddr_dl` 已按 `sdl_len` 校验（`:182-193`） |
| `Core/Processes.swift` | 当前用户进程 CPU/内存、应用归并 | `proc_listpids`/`proc_pidpath` 4096 缓冲/`rusage` 结构 | 通过；只读同用户进程，失败即跳过 |
| `Core/MetricsCenter.swift` | 采样调度与发布 | 线程模型、数据流、调试输出 | 通过；后台串行队列 → 主线程发布；trace 默认关闭（`:140-147`） |
| `Core/TopStream.swift` | `top` 流解析（root 进程补充） | 子进程调用、文本解析、缓冲上限 | 见 F-02、F-03；行缓冲上限 1 MB（`:71`） |
| `Core/NetTop.swift` | `nettop` CSV 解析 | 文本解析、数值边界 | 见 F-03 |
| `Core/Shell.swift` | 外部命令执行 | 是否经过 shell、参数构造、超时 | 通过（`Process` + 固定绝对路径，无 `/bin/sh`、无字符串拼接）；见 F-02 |
| `Core/Formatting.swift` | 数值格式化 | 无外部输入风险 | 通过 |
| `Core/History.swift` | 采样环形缓冲 | 容量有界（4000 点） | 通过 |
| `App/Settings.swift` | 设置持久化、登录项 | 输入白名单、`SMAppService` | 通过（刷新间隔白名单 `:28-29`）；非安全观察见 7.2 |
| `App/StatusBarController.swift` | 状态栏与弹窗 | 右键菜单、事件处理 | 通过 |
| `App/AppDelegate.swift` | 生命周期、唤醒通知 | 通知回调仅重置基线 | 通过 |
| `App/PopoverState.swift` | UI 状态与枚举 | 无风险 | 通过 |
| `App/Preview.swift` | 调试预览渲染 | 任意目录写 PNG | 见 F-05 |
| `main.swift` | 入口 / 参数分派 | `--preview` 参数 | 见 F-05 |
| `UI/MenuBarView.swift` | 菜单栏 AppKit/CoreText 自绘 | 图标栅格化、文本绘制、AX | 通过；无网络/文件/命令执行 |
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
| `Scripts/build.sh` | 构建打包 | `rm -rf` 目标固定、无外部输入 | 通过 |
| `Scripts/make-icon.swift` | 图标生成（开发脚本） | 输出目录来自参数 | 通过（开发工具，不随应用运行） |

## 6. 加固建议优先级

| 优先级 | 建议 | 对应 |
| --- | --- | --- |
| P0 | ✅ 已完成：修复 `describe` 指针传参（commit `f346abc`），IPv6 回归验证通过；建议随 v1.0.1 发布 | F-01 |
| P1 | 看门狗升级为 SIGTERM → 宽限 → SIGKILL；管道读取设置超时 | F-02 |
| P2 | 加固 `top` / `nettop` 文本解析：清洗控制字符、数值范围校验、严格行格式 | F-03 |
| P3 | 发布说明强调先校验 SHA256 再处理 quarantine；条件允许时做 Developer ID 签名与公证 | F-04 |
| P4 | Release 构建用 `#if DEBUG` 剔除 `--preview` 入口 | F-05 |
| P5 | README 增加 "隐私与数据" 小节 | F-06 |

## 7. 已确认的安全实践与其它观察

### 7.1 正面控制

1. **无命令注入面**：所有子进程均为 `Process` + 固定绝对路径（`/usr/bin/top`、`/usr/bin/nettop`、`/usr/sbin/ipconfig`），参数为常量或内核接口名；不使用 `/bin/sh`、不做命令字符串拼接、无 `eval` / AppleScript。
2. **无网络能力**：敏感 API 扫描（`URLSession`、`NSURL`、`CFNetwork`、`NWConnection`、`socket`、`WKWebView`、`osascript`、`system`、`popen` 等）在 `Sources/MonitorBar` 中均无命中；应用不会创建任何网络连接。
3. **零第三方依赖**：`Package.swift` 无 `dependencies`，不存在依赖投毒面。
4. **边界校验**：`NET_RT_IFLIST2` 解析（`SystemReader.swift:188-201`）、`sockaddr_dl` MAC 读取（`InterfaceReader.swift:182-193`）、行缓冲 1 MB 上限（`TopStream.swift:71`）、PID/数值解析失败即丢弃（`TopStream.swift:82-83`、`NetTop.swift:22-24`）。
5. **最小权限**：`LSUIElement`、无 entitlement、无辅助功能/位置等 TCC 权限申请、无特权 helper；root 进程指标通过在普通用户权限下运行 `top` 获得。
6. **配置校验**：刷新间隔只接受 `[1, 2, 3, 5]` 白名单（`Settings.swift:28-29`），其余设置均为布尔值。
7. **仓库卫生**：无密钥/凭据/令牌；`MONITORBAR_TRACE` 默认关闭；未发现被忽略的敏感文件入库（`.gitignore` 排除 `.build/`、`dist/`、`.DS_Store`）。

### 7.2 非安全观察（可靠性，供后续处理）

- `Settings.setLaunchAtLogin` 在失败回滚时通过异步重新赋值 `launchAtLogin`，而 `didSet` 会再次调用 `setLaunchAtLogin`。若 `SMAppService.unregister()` 在未注册状态下同样抛错，存在反复异步赋值的循环风险（`Settings.swift:44-60`）。建议增加"值未变化则直接返回"的守卫。
- `AppDelegate` 的唤醒通知观察者未保存 token，应用生命周期内不注销（单例运行，影响可忽略）。
- `TopStream` 的 `readabilityHandler` 在 `stop()` 时才解绑；若反复开关面板需确保 `stop()` 被调用（当前路径已保证）。

## 8. 附录：审查验证记录

- 审查命令示例：
  - 敏感 API 扫描：`grep -rnE "URLSession|NSURL|CFNetwork|NWConnection|socket\(|WKWebView|osascript|/bin/sh|Process\(|executableURL|eval|..." Sources/MonitorBar`
  - 依赖检查：`cat Package.swift` → 无 `dependencies`
  - 签名/权限：`codesign -dv dist/MonitorBar.app`、`codesign -d --entitlements - dist/MonitorBar.app` → `Signature=adhoc`、`TeamIdentifier=not set`、无 entitlements
  - 配置键：`defaults read app.monitorbar.MonitorBar` → 6 个设置键
- F-01 复现：在 `/tmp` 编译独立复刻程序对比 `describe` 值拷贝与指针直传结果，并用 `ifconfig` 核对真值（输出见 4.1 节）。
- 版本核对：`git log -1` = `b5361eb`（tag `v1.0.0`），与 GitHub Release 资产一致（SHA256 `5311eec9…d1be17`）。
- F-01 修复验证（commit `f346abc`）：重新构建后网络页 Wi-Fi 接口显示 IPv6 `fe80::82b:66cb:324e:7e39%en1`（与 `ifconfig en1` 一致），`lo0` 的 `::1` / `fe80::1%lo0` 解析正常。

---

*报告结束。下次修复 F-01 后建议更新本报告状态并重新执行回归。*
