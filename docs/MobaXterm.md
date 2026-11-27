# MobaXterm 功能和实现线索

调研基准是 Mobatek 在 2026 年 10 月 25 日发布的 Home Edition 26.6，以及厂商公开的功能、文档、许可和版本记录。Windows 客户端与公开组件的许可各自独立。本次查阅了公开资料，并在 Mac 上测试相同机制。没有运行 Windows 26.6，也没有测量闭源程序内部的线程、内存、吞吐量或认证耗时。  
[Home Edition 和版本记录](https://mobaxterm.mobatek.net/download-home-edition.html) · [许可](https://mobaxterm.mobatek.net/license.html)

桌面窗口、连接设置和操作状态的逐项对照见 [界面调研](MobaXterm-UI.md)。

## 性能从哪里来

Mobatek 将内置终端和 SSH 客户端列为基于 PuTTY 的 MoTTY。厂商公开的优化包括把图标和设置窗口延迟到实际需要时创建，优化上千条连接的列表和大目录浏览，降低开启终端语法高亮时的 CPU 消耗，以及让使用同一主机的跳板机和隧道共用 SSH 连接。26.6 加入了新的 64 位 RDP 引擎。版本记录支持这些改动的存在，各项收益在当前环境未测。SSH 压缩可能缩短低速链路传输未压缩内容所需的时间，实际收益取决于内容、带宽和 CPU。  
[组件许可](https://mobaxterm.mobatek.net/license.html#section2) · [MobaXterm 文档](https://mobaxterm.mobatek.net/documentation.html) · [版本记录](https://mobaxterm.mobatek.net/download-home-edition.html)

dongbinShell 使用 SwiftTerm 的原生终端和 PTY，限制每个终端的回滚缓冲为 10,000 行。远程文件在同一条 SSH 连接中打开独立通道，由后台线程读取。上传和下载最多并发等待 32 个 32 KiB 请求，减少逐块等待往返的时间。未测 dongbinShell 与 Windows MobaXterm 的启动耗时、输入延迟或传输吞吐量。  
[SwiftTerm](https://github.com/migueldeicaza/SwiftTerm/tree/v1.99.4) · [OpenSSH 连接复用](https://man.openbsd.org/ssh_config#ControlMaster)

## 为什么连接更耐久

Mobatek 将 SSH 空闲掉线归因于 NAT 或防火墙清除空闲记录，并提供 SSH 保活开关。其历史版本记录对 TCP 保活的默认联动有过改动。当前 Windows 版的发包间隔、默认开关状态，以及网络故障时如何切换状态，均未抓包验证。  
[MobaXterm 常见问题和设置](https://mobaxterm.mobatek.net/documentation.html) · [版本记录](https://mobaxterm.mobatek.net/download-home-edition.html)

SSH 协议保活通过加密通道发送探测，可维持空闲流量并检测失联。IP 地址变化或 TCP 连接已经断开时，tmux 把远程 shell 和程序留在服务器，客户端再开一条连接附着回去。Mosh 通过 SSH 登录，随后使用 UDP，同一个 Mosh 会话可以在网络恢复或客户端换 IP 后继续。服务器重启后的恢复取决于服务器上的程序和数据是否持久化。  
[OpenSSH 保活](https://man.openbsd.org/ssh_config#ServerAliveInterval) · [tmux](https://github.com/tmux/tmux/wiki/Getting-Started) · [Mosh](https://mosh.org/)

## 功能对照

| MobaXterm 的公开能力 | dongbinShell v1.0.0 |
| --- | --- |
| SSH、SFTP、跳板机、端口转发、密钥、SSH agent | 系统 OpenSSH。可配置多跳、本地和远程转发、SOCKS 和压缩，可在隧道窗口管理转发 |
| 标签、分屏、脱离窗口、连接分组、搜索、共享连接、保存工作区 | 标签、双分屏和四分屏、分组、搜索、JSON 导入导出、手动恢复上次连接。没有脱离窗口或共享连接源 |
| SFTP、SCP、目录跟随、拖放、直接编辑、远程权限和属性 | SSH 文件面板和独立 SFTP 标签支持浏览、上传、下载、同名保护和目录操作。SSH 文件面板可跟随终端目录。支持编辑并保存 UTF‑8 远程文件。未实现 SCP 图形后端或权限编辑 |
| Mosh、串口、Telnet、Rlogin、FTP、RDP、VNC、XDMCP | 提供会话入口。部分协议需要外部程序，RDP、VNC 和 XDMCP 各自在独立窗口打开 |
| 内置 X.Org、剪贴板、OpenGL 和显示扩展 | 通过 XQuartz 转发 X11。内置 X server 和 Windows 上的图形参数没有对应实现 |
| S3、浏览器会话、命令广播、宏、日志、语法高亮、远程资源监控 | S3 列表走 AWS CLI。支持多个终端同步输入、终端搜索和 ANSI 颜色。未实现图形 S3、浏览器会话、录制宏、自动日志、内置语法高亮或监控栏 |
| DNS、连通性、端口和网络工具、内置服务、编辑器和差异比较、插件和包管理器 | 打开 DNS、Ping 和单个 TCP 端口诊断，使用本机编辑器处理下载的文件。本地终端可运行本机安装的工具 |
| 专业版 Customizer、主密码、凭据管理、便携版、Windows Hello、智能卡、Windows/WSL 集成 | 连接配置持久化，SSH 密钥和账号由系统 OpenSSH 管理。Windows 专属实现及专业版管理功能未移植 |

来源见 [官方功能](https://mobaxterm.mobatek.net/features.html)、[用户文档](https://mobaxterm.mobatek.net/documentation.html)、[插件列表](https://mobaxterm.mobatek.net/plugins.html)和[版本记录](https://mobaxterm.mobatek.net/download-home-edition.html)。

## 本机测试

- 应用在这台 Apple Silicon Mac 上通过启动、运行本地终端命令、打开新标签和连接表单校验。应用包和解压后的副本均通过签名检查。
- 临时代理在双向无流量 3 秒后关连接。关闭 SSH 协议保活的一路退出码为 255。间隔 1 秒的一路在空闲 8 秒后仍能收发数据。两路都开启 TCP 保活。
- 结束旧 SSH 客户端后，用新连接重新附着，远端 tmux 会话 ID 保持相同。这项验证测试了恢复机制，未等候生产网络上的多次自动重连。
- 本机 SSH 服务先建立交互连接，再通过这条连接打开 SFTP 通道并完成握手，测试时禁止了直接连接作为后备。系统 SFTP 服务还通过管道完成 1,600,123 字节的上传和下载，逐字节对比一致。同名上传被拒绝，原文件完整，临时文件清理成功。含空格、中文和引号的路径通过了目录传输测试。
- 未完成多小时测试、真实跨网切换测试、Windows 对照基准或可选协议的实机测试。
