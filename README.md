# dongbinShell

<img src="Assets/AppIcon.png" alt="dongbinShell 图标" width="128">

dongbinShell 是原生 macOS 远程连接客户端，集成 SSH 终端、远程文件和隧道管理。

## 下载和打开

从 [GitHub Releases](https://github.com/zhou2ding/dongbinShell/releases) 下载 `dongbinShell-macOS-arm64.zip`，解压后打开 `dongbinShell.app`。此安装包支持 Apple Silicon 和 macOS 14 或更新版本。应用包使用临时签名，尚未经过 Apple 公证。

启动时会显示工作区首页。可以直接输入 SSH 地址快速连接，也可以按 ⌘T 打开本地终端。按 ⌘N 打开协议选择和连接设置。主机支持域名、IP 地址和 `~/.ssh/config` 中的 SSH 别名。端口和用户名留空时，OpenSSH 会读取自己的配置。新主机确认、私钥口令和多因素认证在终端里完成。连接列表可通过工具栏导入、导出或恢复。

标签按从左到右的顺序编号，首页不占编号。快捷键也可以在「终端」菜单查看。

| 操作 | 快捷键 |
| --- | --- |
| 关闭当前标签，最后一个关闭后返回首页 | ⌘W 或 ⌘⇧W |
| 下一个标签，末尾循环到第一个 | Ctrl+Tab、⌘⇧] 或 ⌘⌥→ |
| 上一个标签，开头循环到最后一个 | Ctrl+Shift+Tab、⌘⇧[ 或 ⌘⌥← |
| 跳到第 1 至 8 个标签 | ⌘1 至 ⌘8 |
| 跳到最后一个标签 | ⌘9 |
| 回到首页 | ⌘⌥1 |

在「dongbinShell」菜单或工具栏「设置」中点击「检查更新…」，应用会查询 GitHub 最新正式版。有新版时可打开对应发布页查看说明并手动下载，应用不会自动安装或重启。

新建或编辑 SSH、SFTP 或 SSH 隧道连接时，可在「SSH 设置」里勾选「记住密码」，输入登录密码并保存。下次从连接列表打开时会自动尝试一次。密码失效后可在终端手动输入，再到「编辑连接」更新。取消勾选后保存，或者删除连接，都会清除本地密码。

密码以明文保存在当前用户的 `~/Library/Application Support/Harbor/Private/passwords.sqlite3`，同一用户下有权读取此文件的程序也能读取密码。连接导出的 JSON 文件不包含密码。快速连接仍由终端提示输入密码。

SSH 登录时，远程文件面板默认在左侧展开。工具栏的「远程文件」可切换显示，设置里可把它移到右侧。文件面板支持浏览、上传、下载、拖入上传、重命名和删除。远程文件存在时，上传会报告冲突。跟随目录依赖远程 shell 发出 OSC 7，普通 shell 没有配置时仍可手动浏览。

工具栏的「设置」提供「跟随系统」「浅色」「暗色」。切换外观会同步更新终端配色。按 ⌘D 左右分屏，按 ⌘⇧D 上下分屏，按 ⌘⌥D 四分屏。

## 多终端、隧道和文件

工具栏的「多终端输入」可发送一条命令，或选择 2 到 4 个本地终端和已登录的 SSH 终端来同步按键和粘贴。工作区会显示目标数量，点击「停止同步」退出模式。

工具栏的「SSH 隧道」打开独立管理窗口，可以新建、编辑、启动和停止转发。连接需要认证时，dongbinShell 会打开相应的终端。

新建 SFTP 连接会打开独立的图形文件标签。也可以右键点保存的 SSH 连接，用同一组参数打开 SFTP。双击普通 UTF‑8 文件可在 dongbinShell 内编辑并保存回服务器。编辑器支持 2 MB 以内的文件，服务器需要支持 SFTP 的原子替换扩展。保存前会重新核对远程内容。如果文件有变化，编辑器会保留草稿并显示冲突，可以另存为本地副本。

## 长连接

- **SSH 保活**默认每 25 秒发一次协议探测，连续三次无响应就断开。TCP 保活同时开启。在连接设置中可把协议保活间隔设为 0。
- **SSH + tmux**需要远程主机安装 tmux。启用后，同一个保存的连接会重新附着到同一个远程 tmux 会话。连接异常退出后最多自动重连五次。手动断开时也可以随后重新连接。
- **Mosh**需要两端安装 Mosh，还需要远程主机开放其 UDP 端口。在支持的网络上，Mosh 可以在网络切换后继续传输。远程文件、X11 和 SSH 隧道各自使用 SSH。
- 工具栏的**防止空闲睡眠**仅针对 macOS 空闲触发的系统睡眠。合盖、关机或服务端主动结束会话要靠各协议的恢复能力处理。

## 可选协议

系统 OpenSSH 提供 SSH、SFTP、跳板机和本地、远程、SOCKS 转发。串口调用系统 Screen。VNC 使用 macOS 屏幕共享，RDP 调用 FreeRDP，X11 和 XDMCP 依赖 XQuartz。Telnet、Rlogin、FTP 和 Amazon S3 分别使用本机的 telnet、rlogin、lftp 和 AWS CLI。工具缺失时，应用会提示。

## 构建和验证

需要 Swift 6.2 或更新版本。首次构建需要获取 `Package.resolved` 中的 SwiftPM 依赖。运行 `Scripts/build-app.sh` 生成 `dist/dongbinShell.app`。

`Scripts/check-core.sh` 使用系统 SFTP 服务验证文件传输。`python3 Scripts/check-ssh.py` 用只监听本机回环地址的临时 SSH 服务验证保活和 tmux 恢复，后者需要本机安装 tmux。

功能对照、厂商公开的性能改动和实测记录见 [MobaXterm 调研](docs/MobaXterm.md)。

## 许可证

项目采用 [MIT 许可证](LICENSE)。应用包附带 SwiftTerm 的许可证。
