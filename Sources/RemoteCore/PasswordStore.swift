import Foundation
import SQLite3

extension ConnectionProfile {
    public var supportsPassword: Bool {
        kind == .ssh || kind == .sftp || kind == .tunnel
    }

    // An edited destination must never inherit the previous server's password.
    public var passwordScope: String {
        [username, host, port.map(String.init) ?? "", jumpHosts].joined(separator: "\n")
    }
}

public struct PasswordStore {
    // OpenSSH formats password and keyboard-interactive prompts differently.
    // Only accept the entire login prompt, never an arbitrary challenge containing "password".
    public static func isLoginPrompt(_ prompt: String) -> Bool {
        let standard = #/[^\s@()]+@[^\s@()]+'s password:[ \t]*/#
        let interactive = #/\([^\s@()]+@[^\s@()]+\)[ \t]+password:[ \t]*/#
        return prompt.wholeMatch(of: standard.ignoresCase()) != nil ||
            prompt.wholeMatch(of: interactive.ignoresCase()) != nil
    }

    public let file: URL

    public init(file: URL) {
        self.file = file
    }

    public static let local = PasswordStore(file: URL.applicationSupportDirectory
        .appending(path: "Harbor/Private/passwords.sqlite3"))

    public func contains(_ profile: ConnectionProfile) throws -> Bool {
        guard profile.supportsPassword else { return false }
        return try read("1", id: profile.id, scope: profile.passwordScope) != nil
    }

    public func password(id: UUID, scope: String) throws -> String? {
        try read("password", id: id, scope: scope)
    }

    private func read(_ column: String, id: UUID, scope: String) throws -> String? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let db = try openDatabase(writing: false)
        defer { sqlite3_close(db) }
        return try query(db, "SELECT \(column) FROM passwords WHERE id = ? AND scope = ?", [id.uuidString, scope])
    }

    public func save(_ profile: ConnectionProfile, password: String?, saveProfiles: () throws -> Void) throws {
        if password == nil && !FileManager.default.fileExists(atPath: file.path) {
            try saveProfiles()
            return
        }
        let db = try openDatabase(writing: true)
        defer { sqlite3_close(db) }
        try query(db, "PRAGMA secure_delete = ON")
        try query(db, "CREATE TABLE IF NOT EXISTS passwords (id TEXT PRIMARY KEY, scope TEXT NOT NULL, password TEXT NOT NULL)")
        try query(db, "BEGIN IMMEDIATE")
        // Closing the database rolls back the password edit if saving the profile fails.
        if let password {
            guard profile.supportsPassword, !password.isEmpty,
                  !password.contains(where: { $0.isNewline }), !password.contains("\0") else {
                throw ConnectionError.invalid("请输入有效的单行 SSH 密码。")
            }
            try query(db, "INSERT OR REPLACE INTO passwords VALUES (?, ?, ?)",
                      [profile.id.uuidString, profile.passwordScope, password])
        } else {
            try query(db, "DELETE FROM passwords WHERE id = ?", [profile.id.uuidString])
        }
        try saveProfiles()
        try query(db, "COMMIT")
    }

    private func openDatabase(writing: Bool) throws -> OpaquePointer {
        if writing {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let fd = Darwin.open(file.path, O_WRONLY | O_CREAT | O_NOFOLLOW, 0o600)
            guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno)!) }
            close(fd)
        }
        var handle: OpaquePointer?
        let flags = (writing ? SQLITE_OPEN_READWRITE : SQLITE_OPEN_READONLY) | SQLITE_OPEN_NOFOLLOW
        // macOS temporary and relocated home directories can contain symlinked parents.
        guard let parent = realpath(file.deletingLastPathComponent().path, nil) else {
            throw POSIXError(POSIXErrorCode(rawValue: errno)!)
        }
        defer { free(parent) }
        let path = String(cString: parent) + "/" + file.lastPathComponent
        guard sqlite3_open_v2(path, &handle, flags, nil) == SQLITE_OK, let handle else {
            sqlite3_close(handle)
            throw ConnectionError.invalid("无法打开本地密码数据库。请检查文件权限。")
        }
        return handle
    }

    @discardableResult
    private func query(_ db: OpaquePointer, _ sql: String, _ values: [String] = []) throws -> String? {
        func failure() -> ConnectionError {
            .invalid("本地密码数据库操作失败。\(String(cString: sqlite3_errmsg(db)))")
        }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { throw failure() }
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (index, value) in values.enumerated() {
            guard sqlite3_bind_text(statement, Int32(index + 1), value, -1, transient) == SQLITE_OK else {
                throw failure()
            }
        }
        switch sqlite3_step(statement) {
        case SQLITE_ROW: return String(cString: sqlite3_column_text(statement, 0))
        case SQLITE_DONE: return nil
        default: throw failure()
        }
    }
}

extension LaunchCommand {
    public func withSavedPassword(for profile: ConnectionProfile, helper: URL, directory: String) throws -> LaunchCommand {
        guard FileManager.default.isExecutableFile(atPath: helper.path) else {
            throw ConnectionError.invalid("找不到 SSH 密码助手，请重新安装 dongbinShell。")
        }
        var env = environment
        env["SSH_ASKPASS"] = helper.path
        env["SSH_ASKPASS_REQUIRE"] = "force"
        env["DONG_PROFILE"] = profile.id.uuidString
        env["DONG_SCOPE"] = profile.passwordScope
        env["DONG_ATTEMPT"] = directory + "/" + UUID().uuidString
        // exec preserves the PID, so a ProxyJump child cannot use the target's password.
        let script = #"export DONG_DEFAULT_SSH_PID=$$; exec /usr/bin/ssh "$@""#
        return LaunchCommand("/bin/sh", ["-c", script, "ssh"] + arguments, environment: env)
    }
}
