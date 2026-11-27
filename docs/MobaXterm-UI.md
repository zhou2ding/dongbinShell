# MobaXterm 26.6 界面调研

表格保留了项目早期以 Harbor 0.2 命名时的调研状态。当前版本的四分屏、多终端输入、隧道管理、独立 SFTP 标签和远程编辑见 [dongbinShell 使用说明](../README.md)。

Harbor 0.2 已经覆盖首页、连接树、SSH 终端和左侧 SFTP 面板的主要操作。差距最明显的是四分屏、实时多终端输入、隧道管理、远程编辑回写、内嵌远程桌面和完整的设置窗口。只对齐首页和工具栏，无法让这些工作流程一致。

## 调研范围

基准为 Mobatek 于 2026 年 10 月 25 日发布的 Windows Home Edition 26.6。Professional Edition、便携版和 Windows 集成另列。本次核对了厂商的 25 张公开图片、官方演示、手册、版本记录、版本对比和插件目录，记录了 78 项界面、入口和关键状态。官网的演示实际显示的是 **Professional v3.6**。它可以补充历史操作路径，但无法证明 26.6 的外观、菜单顺序或默认值。公开截图也可能来自不同版本。 [26.6 版本记录][changes] · [官方演示][demo] · [官方功能][features] · [版本对比][editions]

本次按 Windows 桌面客户端的范围查阅公开资料，对照 Harbor 0.2 的 [工作区](../Sources/Harbor/WorkspaceView.swift)、[连接设置](../Sources/Harbor/ConnectionForm.swift)、[文件面板](../Sources/Harbor/FileBrowser.swift)、[会话状态](../Sources/Harbor/Workspace.swift)和[协议入口](../Sources/RemoteCore/Connection.swift)。没有在 Windows 26.6 上实机遍历，也没有检查厂商的可执行文件。表中的截图、手册和版本记录分别是对应条目的证据。仅有文字说明的功能，其当前界面细节仍待实机核对。

## 1. 主窗口、连接树和终端

| 界面或入口 | MobaXterm 公开资料显示的行为 | Harbor 0.2 对照 | 证据 |
| --- | --- | --- | --- |
| 主窗口和工具栏 | 工具栏提供新建连接、服务、连接管理、分屏、多终端输入、隧道、包管理、设置和 X Server 等入口。菜单和工具栏入口有重叠。 | 已有常用工具栏。服务、包管理和 X Server 控制缺失。 | [主窗口截图][main-shot] · [演示][demo] |
| 首页 | 首页提供启动本地终端、新建连接、搜索和最近使用的连接。版本记录还提到恢复上次打开的连接。 | 有快速 SSH、本地终端和最近连接，恢复入口在设置中。首页各入口的排序和提示不同。 | [主界面截图][desktop-shot] · [版本记录][changes] |
| 快速连接 | 可查找保存的连接。版本记录说明搜索可用连接备注。 | 首页可直接输入 SSH 地址，连接树另有搜索。没有合并搜索，也不搜索备注。 | [版本记录][changes] |
| 连接树 | 支持目录、展开和折叠。较新版本用圆点标示已打开的连接，点击圆点跳到对应标签。 | 有分组、折叠、搜索和当前连接标记。分组是单层，其他打开的连接没有独立圆点。 | [连接树截图][sessions-shot] · [版本记录][changes] |
| 连接右键菜单 | 可编辑、删除、移动、导入导出及创建桌面快捷方式。26.4 加入用同一组 SSH 参数打开 SFTP 的操作。 | 可新开标签、编辑、复制和移除。缺少移动、快捷方式和直接转开 SFTP。 | [会话管理手册][sessions-manual] · [版本记录][changes] |
| 连接目录菜单 | 右键目录可以批量启动其连接，也有共享目录入口。 | 没有目录菜单或批量打开。 | [会话管理手册][sessions-manual] · [共享连接手册][shared-manual] |
| 连接导入和分享 | 可导入第三方连接，并把连接共享给团队。共享来源可用文件、HTTP(S)、FTP(S) 或 SSH/SFTP。版本记录还提到刷新和有权限时编辑共享内容。 | 有 Harbor JSON 导入导出。没有第三方格式或持续同步的共享连接。 | [共享连接手册][shared-manual] · [版本记录][changes] |
| 标签切换 | 多个连接在独立标签中运行，支持快捷键切换。 | 支持标签和首页。快捷键和切换操作仍需逐项对照。 | [标签手册][tabs-manual] · [快捷键手册][shortcuts] |
| 标签菜单和外观 | 版本记录列出拖动排序、标签颜色、关闭其他标签、锁定标题、后台活动和断线标记。 | 有断开、重连和关闭标签。缺少拖动排序、颜色、活动标记和批量关闭。 | [书签设置][bookmark] · [版本记录][changes] |
| 双分屏和四分屏 | 同一窗口可以左右、上下显示两个终端，也可以显示四个终端。 | 支持左右和上下双分屏。四分屏缺失。 | [分屏手册][split] |
| 分离标签 | 可把当前连接分离到窗口，以便移到另一台显示器。 | 终端留在同一工作区窗口。 | [分离标签手册][detach] |
| 多终端输入 | 打开后可边看多个终端，边把按键实时发到这些终端。 | 通过表单勾选目标，再发送整条命令。无法实时同步按键。 | [多终端截图][multiexec-shot] · [手册][manual] |
| 紧凑模式、弹出终端 | 手册说明紧凑模式。版本记录还列出可设为浮动窗口的弹出终端。 | 可隐藏连接树，使用 macOS 原生全屏。没有独立紧凑模式或弹出终端。 | [常见问题][misc-faq] · [版本记录][changes] |
| 本地终端 | 可从首页或工具栏启动。本地终端可运行 Unix 命令和 Windows 命令，并与 Windows 文件系统集成。 | 支持启动 macOS 本地 shell。Cygwin、Windows 磁盘映射、注册表和 WSL 属于不同平台。 | [本地终端手册][local-manual] |
| 终端查找、文本和日志 | 支持文本操作和保存输出。自动日志是单独的开关，可配置位置，版本记录提到时间戳。 | 有终端查找、复制粘贴和字号调整。没有对应的导出终端文本或自动日志界面。 | [终端设置][terminal-global] · [终端常见问题][terminal-faq] |
| 粘贴和输入法 | 可设置右键粘贴、多行确认或逐行延时。26.6 加了在终端中显示的输入法组合界面。 | 使用 SwiftTerm 和 macOS 输入法。没有专用多行确认、逐行延时或对应设置页。 | [终端设置][terminal-global] · [连接内终端设置][terminal-session] · [26.6 版本记录][changes] |

## 2. 新建连接窗口和各协议的设置

| 界面或入口 | MobaXterm 可核对的输入和行为 | Harbor 0.2 对照 | 证据 |
| --- | --- | --- | --- |
| 协议选择 | 新建连接窗口让用户先选连接类型，再显示该类型的设置。公开图片和版本记录涉及终端、远程桌面、文件、Shell、网页和 S3。 | 有 12 种入口，其中 SSH 隧道单独列出。缺少 Rsh、File、Browser 和保存的 Shell 连接。 | [协议截图][protocol-shot] · [连接窗口截图][session-dialog] · [版本记录][changes] |
| SSH 基础设置 | 主机、用户、端口可单独设置。 | 已有相应字段，支持 OpenSSH 别名。 | [SSH 设置][ssh-manual] |
| SSH 高级和专家设置 | 包括认证、压缩、X11、登录后命令、命令结束后继续、远程桌面环境、语言环境和文件浏览方式。26.4 增加智能卡证书选择。 | 有密钥、压缩、X11、保活和 tmux。缺少登录后命令、远程环境和 SSH 浏览器类型等专用设置。 | [SSH 设置][ssh-manual] · [版本记录][changes] |
| 跳板机和网络设置 | SSH 可通过跳板机连接，文件浏览跟随同一通路。官方还列出 Telnet、RDP 和 VNC 的跳板机入口。 | 在使用 OpenSSH 的连接中可配多跳。外部桌面客户端没有对应的跳板机设置。 | [跳板机截图][gateway-shot] · [网络设置][network-session] |
| 连接专用终端设置 | 单个连接可覆盖终端颜色、字体、退格键、日志和粘贴延时。 | 可调当前终端字号。没有完整的按连接保存和继承设置。 | [连接内终端设置][terminal-session] |
| 书签设置 | 可锁定标签标题，并选择连接结束后是否提示重新连接。版本记录还列出专用图标、备注和启动宏。 | 保存名称和分组。重连操作和 tmux 自动重连有自己的设置。缺少独立书签设置页。 | [书签设置][bookmark] · [版本记录][changes] |
| Telnet | 有主机、用户名和端口，手册列出阻止应用在此连接活动时退出。版本记录还提到协商、回车和保活选项。 | 调用本机 Telnet 工具。缺少对应专家设置。 | [Telnet 设置][telnet] · [版本记录][changes] |
| Rsh | 公开演示和手册中的历史界面和功能资料有 Rsh。26.6 的具体字段未实测。 | 没有 Rsh 会话入口。 | [协议截图][protocol-shot] · [Rsh 手册][rsh] |
| Rlogin | 可建远程终端连接。字段、提示和默认值需实机核对。 | 调用本机 Rlogin 工具，须另行安装。未做 Windows 对照。 | [连接管理][sessions-manual] |
| RDP 基础设置 | 配置服务器、端口、用户、控制台、图形和重定向选项，连接后在应用标签中显示远程桌面。 | 配置地址后启动 FreeRDP 外部窗口。没有内嵌桌面。 | [RDP 截图][rdp-shot] · [RDP 设置][rdp] |
| RDP 高级和专家设置 | 手册和版本记录列出键盘与剪贴板、磁盘和打印机、CredSSP、网关、智能卡、WebAuthn、RemoteGuard 和 PublicMode。26.6 加入新的 64 位引擎。 | 表单缺少这些原生设置。外部 FreeRDP 的可用选项需要另行核实。 | [RDP 设置][rdp] · [26.5 与 26.6 版本记录][changes] |
| VNC | 有独立的连接设置和桌面标签。版本记录包含窗口、显示编码和鼠标交互改动。 | 使用 macOS 屏幕共享外部窗口。 | [VNC 设置][vnc] · [版本记录][changes] |
| XDMCP | 可指定服务器或连接到任意可用服务器，并配置屏幕、Num Lock 和剪贴板。 | 调用外部 XQuartz，主要设置目的主机和端口。 | [XDMCP 截图][xdmcp-shot] · [XDMCP 设置][xdmcp] |
| FTP 和 FTPS | 图形文件连接可选择被动模式、FTPS、数据通道加密和 ASCII 传输。 | 入口调用 lftp，缺少图形传输页和对应选项。 | [FTP 设置][ftp] · [版本记录][changes] |
| 独立 SFTP | 可创建独立图形文件连接，配置目标、密钥和 ASCII 模式。26.4 支持用 SSH 连接参数直接打开。 | 独立 SFTP 开在命令行标签。图形浏览只随 SSH 终端出现。 | [SFTP 设置][sftp] · [版本记录][changes] |
| Mosh | 设置目标、用户、SSH 端口和密钥。界面运行依赖服务端的 Mosh。 | 可配置并调用本机 Mosh。跨网切换和界面提示未做 Windows 对照。 | [Mosh 设置][mosh] |
| 串口 | 可设串口参数。版本记录列出启动时选择设备、日志和启动宏。 | 提供 macOS 串口选择和波特率，交给 Screen。其余控制项和实机行为未对照。 | [连接窗口截图][session-dialog] · [版本记录][changes] |
| Shell 和 WSL | 可将本机 shell 或 WSL 发行版存成连接。版本记录涉及 PowerShell、外部 Bash 和 WSL。 | 可直接打开 macOS 本地终端。没有同等的可保存 Shell 连接。WSL 为 Windows 功能。 | [Shell 版本记录][changes] |
| Browser | 版本记录证实有浏览器连接，26.6 还改动了 Firefox 引擎的首次启动。可用引擎和默认值待核对。 | 没有内嵌浏览器或网页连接。 | [浏览器版本记录][changes] |
| File | 版本记录列出打开文件或目录的 File 连接类型。26.6 的完整支持范围待核对。 | 没有 File 连接类型。 | [File 版本记录][changes] |
| Amazon S3 | 有图形存储桶视图。版本记录列出区域识别、签名和文件操作。 | 调用 AWS CLI 列出对象。没有图形存储桶管理。 | [S3 版本记录][changes] |

## 3. SSH 文件面板、连接状态和监控

| 界面或入口 | MobaXterm 可核对的行为 | Harbor 0.2 对照 | 证据 |
| --- | --- | --- | --- |
| 认证过程 | 首次主机密钥、密码、密钥口令和交互式提示影响连接流程。26.6 改进了多行 PAM 和提示中的链接检测。 | OpenSSH 把认证问题显示在终端。没有额外的 PAM 专用提示界面。 | [SSH 常见问题][ssh-faq] · [版本记录][changes] |
| 主机密钥变化 | 有可见的主机身份变化提示。不同引擎和版本下的对话框、按钮及默认项待实机验证。 | OpenSSH 在终端中报告 host key 变化并按配置处理。 | [SSH 常见问题][ssh-faq] |
| 文件面板自动打开 | 登录 SSH 时可自动打开文件浏览器。26.4 允许调整位置，以便文件和连接树同时显示。 | 已实测 SSH 登录后在左侧打开 SFTP 文件列表。可切换左右。 | [SSH 文件面板截图][ssh-browser-shot] · [版本记录][changes] |
| 文件浏览方式 | 可禁用浏览器，或选择 SFTP、普通 SCP、加速 SCP。版本记录还涉及复用 SSH 通道及连接失败时的处理。 | 图形面板使用 SFTP 和已有 SSH 连接。没有 SCP 图形后端。 | [SSH 设置][ssh-manual] · [版本记录][changes] |
| 目录跟随 | 文件浏览器可跟随 SSH 终端目录。26.6 改进了文件浏览器隐藏时的目录跟随。 | 已实测 shell 报告 OSC 7 时跟随目录。其他 shell 的行为和隐藏期间的对应规则还未对照。 | [SSH 设置][ssh-manual] · [26.6 版本记录][changes] |
| 路径、文件列表和右键 | 浏览器有路径、文件和目录列表。版本记录还列出属性、Unix 权限、排序、隐藏项和复制路径。 | 有路径、大小、显示隐藏项、复制路径、创建目录、重命名和删除。没有权限编辑或完整属性页。 | [SFTP 浏览器截图][sftp-browser-shot] · [版本记录][changes] |
| 拖放和传输状态 | 支持从本机向远程及从远程向本机拖放。版本记录还提到文件同名处理及传输进行中的提示。 | 支持拖入上传、保存对话框下载、进度和同名保护。没有从面板向外拖放下载。 | [SSH 文件截图][ssh-browser-shot] · [版本记录][changes] |
| 修改远程文件 | 双击从文件面板打开，保存后可写回远程。版本记录还提到远程编辑状态和与其他文件比较。 | 下载本地副本并打开。没有保存回写或内嵌比较。 | [编辑器截图][editor-shot] · [SSH 浏览说明][manual] · [版本记录][changes] |
| 远程资源监控 | SSH 连接可显示 CPU、内存、分区等信息。版本记录还列出监控项选择、复制和保存信息。 | 状态栏显示连接状态、目标和保活间隔。没有远程资源采样或监控栏。 | [资源监控截图][monitor-shot] · [版本记录][changes] |
| 连接结束和恢复 | 手册有连接结束时的重连提示选项。版本记录列出断线标签和 SSH 跳板机重连。 | 可手动重连。SSH 加 tmux 时有有限次数的自动重连。两边的触发、提示和终端保留行为未逐项对照。 | [书签设置][bookmark] · [版本记录][changes] |
| 文件不可用和协议限制 | 手册和版本记录提到密码提示、设备不支持文件浏览、文件浏览失败和传输进行中的情况。错误文案及重新操作路径待实机验证。 | 有等待登录、SSH 断开、目录为空、操作失败和进度状态。没有按设备类型自动调整的完整行为。 | [SSH 常见问题][ssh-faq] · [版本记录][changes] |

## 4. 管理窗口和内置工具

| 界面或入口 | MobaXterm 可核对的行为 | Harbor 0.2 对照 | 证据 |
| --- | --- | --- | --- |
| 隧道管理窗口 | 集中管理 SSH 隧道，列出多个隧道及其运行状态，可新建、修改、启动和停止。 | 有本地、远程和 SOCKS 转发的连接表单及终端标签。缺少集中管理窗口。 | [隧道管理截图][tunnels-shot] · [隧道手册][tunnels-manual] |
| 隧道新建向导 | 可选转发方向，分别输入监听端口、SSH 服务器和目的地址。 | 已有三种转发方式及字段，默认监听回环地址。向导步骤和状态反馈未对齐。 | [隧道管理截图][tunnels-shot] · [隧道常见问题][tunnels-faq] |
| 本地服务管理 | 工具栏提供本地服务开关。手册举例 HTTP、FTP、SSH/SFTP、Telnet、TFTP，版本对比还注明 NFS 和 Cron 的运行时限制。 | 没有服务管理界面。 | [本地服务截图][services-shot] · [服务手册][services-manual] · [版本对比][editions] |
| 工具菜单和侧栏 | 官方截图显示工具聚合入口。手册和版本记录列出编辑、网络、密钥、系统和 X11 工具。 | 只有网络诊断入口及远程文件相关操作。 | [工具菜单截图][tools-shot] · [内置工具手册][tools-manual] |
| 网络诊断 | 手册和版本记录列出网络扫描、端口检查、流量查看、HTTP 探测和带宽测试等工具。各工具的现行界面待实机核对。 | 有 DNS、Ping、单个 TCP 端口连通性。 | [网络工具手册][network-tools] · [高级功能][advanced-faq] |
| X Server 开关和图标 | 可从工具栏查看或控制 X Server，支持按显示方式运行 X11 程序。 | 没有内置 X Server 或开关。SSH X11 转发依赖 XQuartz。 | [X11 示例][x11-shot] · [X11 常见问题][x11-faq] |
| X11 应用和远程桌面 | 有独立窗口、完整远程桌面及 OpenGL 扩展的演示。 | 系统侧可借助 XQuartz。应用中缺少对应的显示模式和管理界面。 | [X11 功能][features] · [XDMCP 截图][xdmcp-shot] |
| 本地密钥管理 | 工具菜单有图形密钥生成器。可管理 SSH 密钥，较新版本另有智能卡证书管理。 | 可选择已有密钥，由系统 OpenSSH 和 agent 使用。没有密钥生成器或证书管理界面。 | [密钥手册][key-manual] · [版本记录][changes] |
| MobAgent | 可在设置中管理 SSH agent。版本记录涵盖外部 agent 和智能卡。 | 可沿用系统已有 agent。没有专用 agent 设置窗口。 | [版本记录][changes] |
| 宏侧栏和管理 | 提供录制、保存和回放，用于重复终端操作。版本记录还列出启动宏、嵌套宏和宏选择入口。 | 没有宏管理和录制。一次性发送命令是另一项操作。 | [宏截图][macros-shot] · [版本记录][changes] |
| 文本编辑器 | 提供编辑、语法高亮、搜索、编码、远程文件显示和独立外观设置。 | 以用户的本机编辑器打开文件副本。没有应用内编辑器。 | [文本编辑器截图][editor-shot] · [版本记录][changes] |
| 文件比较和目录比较 | 手册列出文件比较与目录比较。版本记录还有合并、搜索和从 SSH/SFTP/FTP/S3 入口比较文件。 | 没有应用内比较工具。 | [内置工具手册][tools-manual] · [版本记录][changes] |
| 终端语法规则 | 可设终端输出的匹配规则，即使远程程序没有输出 ANSI 颜色，也可以突出文字。 | 支持 ANSI 颜色和主题。没有规则编辑器。 | [终端高亮截图][syntax-shot] · [终端设置][terminal-global] |
| 图片查看与其他辅助工具 | 手册列出图片查看器、屏幕保护程序等辅助工具，并提供部分工具的独立启动入口。 | 无内置图片查看器或对应工具面板。 | [内置工具手册][tools-manual] · [启动入口][startup-manual] |
| 包管理与插件 | MobApt 从终端操作。可通过插件目录扩充本地环境。插件不一定有独立图形界面。 | 可从本地终端运行本机已安装工具。没有 MobApt 或插件管理界面。 | [包管理截图][packages-shot] · [插件目录][plugins] |
| 游戏及可选工具 | 公开资料和专业版说明提到游戏与可移除的组件。完整列表有版本差异。 | 无游戏菜单。 | [官方许可组件][license] · [版本对比][editions] |

## 5. 全局设置、凭据、发行版和 Windows 集成

| 界面或入口 | MobaXterm 可核对的行为 | Harbor 0.2 对照 | 证据 |
| --- | --- | --- | --- |
| 通用设置 | 持久化主目录和根目录、默认编辑器、资源管理器菜单、共享连接、密码管理和快捷键均有设置入口。 | 有设置弹出面板。配置保存到 macOS 用户目录。缺少对应通用设置页。 | [设置窗口截图][settings-shot] · [通用设置][general] |
| 终端全局设置 | 可配色、字体、字符集、滚动条、关闭确认、活动追踪、退格键、粘贴、语法规则和日志。 | 有外观、终端查找和字号操作。缺少大部分同等设置项。 | [终端全局设置][terminal-global] |
| X11 全局设置 | 涉及引擎、键盘、启动项、显示器、显示编号、剪贴板、Xorg、OpenGL 和访问控制。 | 只在 SSH 连接设置中启用 X11 转发。 | [X11 全局设置][x11-settings] |
| 显示和主题 | 公开资料列出深浅主题、缩放、显示与绘制相关设置。新旧版本的位置和选项有差异。 | 已实测浅色和暗色切换。发布包默认跟随 macOS。完整显示设置未对齐。 | [暗色截图][dark-shot] · [显示设置][display] · [版本记录][changes] |
| SSH 全局设置 | 涉及保活、agent、文件面板和兼容性。26.4 到 26.6 对智能卡和文件跟随有更新。 | 保活和密钥主要按连接设置。文件面板显隐和位置在设置面板。没有同等的独立 SSH 页。 | [SSH 常见问题][ssh-faq] · [版本记录][changes] |
| 快捷键管理 | 可查看和配置全局快捷键，也有终端和标签级的操作说明。 | 有固定的 macOS 菜单快捷键。没有可编辑映射的窗口。 | [通用设置][general] · [快捷键手册][shortcuts] |
| 记住密码和主密码窗口 | 有密码保存开关、已保存凭据管理和主密码配置。相关解锁及迁移界面的当前样式待核对。 | 没有应用内密码库和主密码。认证由 OpenSSH 及本机配置处理。 | [主密码截图][password-shot] · [通用设置][general] |
| 智能卡和 Windows 身份验证 | 版本记录列出 SSH 智能卡证书管理、RDP 智能卡、Windows Hello 和 WebAuthn 相关选项。是否可见与环境有关。 | 没有对应界面。外部客户端能力不能算作 Harbor 覆盖。 | [RDP 设置][rdp] · [版本记录][changes] |
| 整体配置导入、导出和重置 | 设置菜单提供导入导出单个配置文件和部分或整体重置。连接导入导出又是另一入口。 | 只导入导出连接 JSON。外观和其他设置不会随文件导出。 | [版本记录][changes] |
| 帮助、关于与版本提示 | 官网有手册和版本更新入口。应用内部帮助、关于、更新提示及其不同状态未逐页核实。 | 项目有 README。未确认等价的应用内界面。 | [官方手册][manual] · [版本记录][changes] |
| 便携版、安装版和首启 | Home Edition 同时提供便携版与安装版。持久化目录、配置文件、安装流程和首次提示的组合可能不同。 | Harbor 提供 macOS 应用包和 ZIP。没有对应的便携配置界面或 Windows 安装流程。 | [Home Edition 下载][changes] · [通用设置][general] |
| Windows 托盘和系统入口 | 手册列出托盘启动、目录右键、桌面快捷方式及 URL 注册入口。 | 没有对应的 macOS 菜单栏、Finder 或 URL 入口。 | [启动和系统入口][startup-manual] · [通用设置][general] |
| Professional Customizer | 可设置启动信息、标志、预设和分发设置，隐藏功能，以及调整安全选项。部分控制只对专业版可见。 | 没有管理和分发工具。 | [Customizer 截图][customizer-shot] · [版本对比][editions] · [版本记录][changes] |
| 版本限制和许可相关提示 | 官网列出 Home 有 12 个连接、2 个隧道、4 个宏的上限，以及部分服务的 360 秒运行限制。触发限制时的对话框未实机核对。 | 没有同等的版本限制界面。 | [版本对比][editions] |

## 按操作验收

| 操作 | 完成标准 |
| --- | --- |
| 从连接树工作 | 搜索一个保存的连接，打开后可从树回到原标签。折叠分组和切换首页不会关闭连接。分别核对单条连接和目录操作。 |
| 新建和编辑连接 | 切换协议时只出现相应字段。分别用有效值、无效值和已有设置验证保存与取消，再核对高级设置对连接的实际影响。 |
| 查看多终端 | 同时验证标签、双分屏、四分屏、分离窗口和实时多终端输入。比较原连接是否保持，以及键盘事件到达哪些窗格。 |
| 登录及管理远程文件 | 首次认证后自动打开文件面板。验证目录跟随、双向拖放、同名冲突、远程文件编辑回写和连接断开时的错误状态。 |
| 管理隧道和服务 | 在一个窗口内区分创建、启动、停止、失败和重连。验证列表状态与实际连接一致。 |
| 切换外观和短时断线 | 在终端、文件面板、表单和工具窗口中切换浅色和暗色。记录未执行命令、当前路径、传输状态和已有连接是否受到影响。 |
| 远程桌面和 X11 | 分别验证打开、认证、证书提示、分辨率变化、剪贴板、断开重连和关闭。区分原应用内的界面和 macOS 外部程序。 |
| 设置、共享和版本差异 | 保存全局设置，关闭并重开。核对会话级覆盖、导入导出、共享来源、凭据提示、便携版和专业版中特有的入口。 |

完整度仍需 Windows 26.6 实机核对，主要空白是每种协议的专家子页、完整右键菜单、认证和传输错误弹窗、无内容和权限不足状态、安装版首启，以及 Professional 版本的条件入口。截图中显示的键位、默认值、按钮排序或颜色也需要以该版本实机为准。

[changes]: https://mobaxterm.mobatek.net/download-home-edition.html
[demo]: https://mobaxterm.mobatek.net/demo.html
[features]: https://mobaxterm.mobatek.net/features.html
[editions]: https://mobaxterm.mobatek.net/download.html
[plugins]: https://mobaxterm.mobatek.net/plugins.html
[license]: https://mobaxterm.mobatek.net/license.html
[manual]: https://mobaxterm.mobatek.net/documentation.html
[sessions-manual]: https://mobaxterm.mobatek.net/documentation.html#2_1_7
[shared-manual]: https://mobaxterm.mobatek.net/documentation.html#5_5
[tabs-manual]: https://mobaxterm.mobatek.net/documentation.html#2_1_1
[shortcuts]: https://mobaxterm.mobatek.net/documentation.html#5_3
[split]: https://mobaxterm.mobatek.net/documentation.html#2_1_2
[detach]: https://mobaxterm.mobatek.net/documentation.html#2_1_3
[local-manual]: https://mobaxterm.mobatek.net/documentation.html#2_2
[network-tools]: https://mobaxterm.mobatek.net/documentation.html#2_3
[tools-manual]: https://mobaxterm.mobatek.net/documentation.html#2_4
[services-manual]: https://mobaxterm.mobatek.net/documentation.html#2_1_4
[tunnels-manual]: https://mobaxterm.mobatek.net/documentation.html#2_1_5
[general]: https://mobaxterm.mobatek.net/documentation.html#3_1
[terminal-global]: https://mobaxterm.mobatek.net/documentation.html#3_2
[x11-settings]: https://mobaxterm.mobatek.net/documentation.html#3_3
[display]: https://mobaxterm.mobatek.net/documentation.html#3_4
[ssh-manual]: https://mobaxterm.mobatek.net/documentation.html#4_1
[telnet]: https://mobaxterm.mobatek.net/documentation.html#4_2
[xdmcp]: https://mobaxterm.mobatek.net/documentation.html#4_3
[rdp]: https://mobaxterm.mobatek.net/documentation.html#4_4
[vnc]: https://mobaxterm.mobatek.net/documentation.html#4_5
[ftp]: https://mobaxterm.mobatek.net/documentation.html#4_6
[sftp]: https://mobaxterm.mobatek.net/documentation.html#4_7
[mosh]: https://mobaxterm.mobatek.net/documentation.html#4_8
[terminal-session]: https://mobaxterm.mobatek.net/documentation.html#4_9
[network-session]: https://mobaxterm.mobatek.net/documentation.html#4_10
[bookmark]: https://mobaxterm.mobatek.net/documentation.html#4_11
[key-manual]: https://mobaxterm.mobatek.net/documentation.html#5_1
[rsh]: https://mobaxterm.mobatek.net/documentation.html#5_2
[startup-manual]: https://mobaxterm.mobatek.net/documentation.html#5_4
[x11-faq]: https://mobaxterm.mobatek.net/documentation.html#6_2
[ssh-faq]: https://mobaxterm.mobatek.net/documentation.html#6_3
[tunnels-faq]: https://mobaxterm.mobatek.net/documentation.html#6_5
[terminal-faq]: https://mobaxterm.mobatek.net/documentation.html#6_6
[advanced-faq]: https://mobaxterm.mobatek.net/documentation.html#6_7
[misc-faq]: https://mobaxterm.mobatek.net/documentation.html#6_8
[main-shot]: https://mobaxterm.mobatek.net/doc/mobaxterm-main-window.png
[desktop-shot]: https://mobaxterm.mobatek.net/img/slider/MobaXterm.png
[session-dialog]: https://mobaxterm.mobatek.net/doc/network-sessions-manager.png
[settings-shot]: https://mobaxterm.mobatek.net/doc/global-settings-window.png
[protocol-shot]: https://mobaxterm.mobatek.net/img/slider/Network-sessions.png
[dark-shot]: https://mobaxterm.mobatek.net/img/slider/Cool-features.png
[x11-shot]: https://mobaxterm.mobatek.net/img/slider/Xclock.png
[rdp-shot]: https://mobaxterm.mobatek.net/img/slider/RDP.png
[xdmcp-shot]: https://mobaxterm.mobatek.net/img/slider/Remote-Unix-Xdmcp.png
[ssh-browser-shot]: https://mobaxterm.mobatek.net/img/slider/Cool-feature-ssh-browser.png
[monitor-shot]: https://mobaxterm.mobatek.net/img/slider/Cool-feature-remote-monitoring.png
[sessions-shot]: https://mobaxterm.mobatek.net/img/moba/features/feature-sessions.png
[sftp-browser-shot]: https://mobaxterm.mobatek.net/img/moba/features/feature-sftp-browser.png
[multiexec-shot]: https://mobaxterm.mobatek.net/img/moba/features/feature-multiexec.png
[services-shot]: https://mobaxterm.mobatek.net/img/moba/features/feature-servers.png
[tools-shot]: https://mobaxterm.mobatek.net/img/moba/features/feature-tools.png
[gateway-shot]: https://mobaxterm.mobatek.net/img/moba/features/feature-ssh-gateway.png
[tunnels-shot]: https://mobaxterm.mobatek.net/img/moba/features/feature-ssh-tunnels.png
[packages-shot]: https://mobaxterm.mobatek.net/img/moba/features/feature-package-manager.png
[editor-shot]: https://mobaxterm.mobatek.net/img/moba/features/feature-mobatexteditor.png
[macros-shot]: https://mobaxterm.mobatek.net/img/moba/features/feature-macros.png
[password-shot]: https://mobaxterm.mobatek.net/img/moba/features/feature-master-password.png
[syntax-shot]: https://mobaxterm.mobatek.net/img/moba/features/feature-syntax-highlighting.png
[customizer-shot]: https://mobaxterm.mobatek.net/img/moba/features/feature-customizer.png
