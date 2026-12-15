import Darwin
import Foundation
import RemoteCore

// OpenSSH invokes this helper for every interactive prompt, including host keys and MFA.
let env = ProcessInfo.processInfo.environment
guard CommandLine.arguments.count == 2 else { exit(1) }
let prompt = CommandLine.arguments[1]
let mode = env["SSH_ASKPASS_PROMPT"]
if mode == "none" {
    FileHandle.standardError.write(Data(prompt.utf8))
    exit(0)
}

if mode == nil, env["DONG_DEFAULT_SSH_PID"] == String(getppid()),
   prompt.hasSuffix("'s password: ") && prompt.contains("@"),
   let rawID = env["DONG_PROFILE"], let id = UUID(uuidString: rawID),
   let scope = env["DONG_SCOPE"], let marker = env["DONG_ATTEMPT"] {
    // Use the saved password once per SSH process. A retry always goes to the user.
    if mkdir(marker, 0o700) == 0 {
        do {
            if let password = try PasswordStore.local.password(id: id, scope: scope) {
                print(password)
                exit(0)
            }
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
        }
    }
}

let confirm = mode == "confirm"
var buffer = [CChar](repeating: 0, count: 4096)
let flags = RPP_REQUIRE_TTY | (confirm ? RPP_ECHO_ON : RPP_ECHO_OFF)
guard readpassphrase(prompt, &buffer, 4096, flags) != nil else { exit(1) }
let answer = String(cString: buffer)
if confirm { exit(answer.lowercased() == "yes" ? 0 : 1) }
print(answer)
