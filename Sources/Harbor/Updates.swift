import AppKit
import RemoteCore

extension Workspace {
    func checkForUpdates() {
        guard !checkingUpdates else { return }
        checkingUpdates = true
        Task {
            let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "未知"
            let alert = NSAlert()
            let releases = URL(string: "https://github.com/zhou2ding/dongbinShell/releases")!
            var destination: URL?
            var failed = false
            do {
                var request = URLRequest(url: URL(string: "https://api.github.com/repos/zhou2ding/dongbinShell/releases/latest")!,
                                         cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
                request.setValue("dongbinShell/\(current)", forHTTPHeaderField: "User-Agent")
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                    throw URLError(.badServerResponse)
                }
                let release = try JSONDecoder().decode(Release.self, from: data)
                switch try release.compare(to: current) {
                case .orderedDescending:
                    alert.messageText = "发现新版本 \(release.tag_name)"
                    alert.informativeText = "当前版本为 \(current)。前往 GitHub 查看更新说明并下载安装包。"
                    destination = releases.appending(path: "tag/\(release.tag_name)")
                    alert.addButton(withTitle: "查看并下载")
                    alert.addButton(withTitle: "稍后")
                case .orderedSame, .orderedAscending:
                    alert.messageText = "没有可用更新"
                    alert.informativeText = "当前版本 \(current)\nGitHub 最新正式版 \(release.tag_name)"
                    alert.addButton(withTitle: "好")
                }
            } catch {
                failed = true
                alert.messageText = "无法检查更新"
                alert.informativeText = "当前版本 \(current)\n\(error.localizedDescription)"
                alert.addButton(withTitle: "重试")
                alert.addButton(withTitle: "打开发布页")
                alert.addButton(withTitle: "取消")
            }
            checkingUpdates = false
            let choice = alert.runModal()
            if choice == .alertFirstButtonReturn {
                if let destination { NSWorkspace.shared.open(destination) }
                else if failed { checkForUpdates() }
            } else if choice == .alertSecondButtonReturn && failed {
                NSWorkspace.shared.open(releases)
            }
        }
    }
}
