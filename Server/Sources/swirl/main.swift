import Foundation
import SwirlServer

let usage = """
Swirl \(SwirlVersion.string), a Wired 1.1 server.

Usage:
  swirl [--root <dir>]                     Run the server
  swirl passwd <user> <password> [--root <dir>]
                                           Set an account's password ("" for none)
  swirl --help

The server root defaults to \(ServerPaths.defaultRoot.path).
It holds swirl.json (settings), users, groups, news.json, the TLS
certificate and the "files" folder. Anything missing is created on start.
"""

var arguments = Array(CommandLine.arguments.dropFirst())
var root = ServerPaths.defaultRoot

if let i = arguments.firstIndex(of: "--root") {
    guard i + 1 < arguments.count else {
        FileHandle.standardError.write(Data("--root needs a directory\n".utf8))
        exit(64)
    }
    root = URL(fileURLWithPath: (arguments[i + 1] as NSString).expandingTildeInPath)
    arguments.removeSubrange(i...(i + 1))
}

if arguments.contains("--help") || arguments.contains("-h") {
    print(usage)
    exit(0)
}

do {
    if arguments.first == "passwd" {
        guard arguments.count == 3 else {
            print(usage)
            exit(64)
        }
        try SwirlServer.ServerSetup.setPassword(root: root, user: arguments[1], password: arguments[2])
        print("Password for \"\(arguments[1])\" updated.")
        exit(0)
    }
    guard arguments.isEmpty else {
        print(usage)
        exit(64)
    }

    if let password = try ServerSetup.prepare(root: root) {
        Log.info("Created the \"admin\" account with password: \(password)")
        Log.info("Change it any time with: swirl passwd admin <new password>")
    }

    let server = try WiredServer(root: root)
    try server.start()

    signal(SIGINT, SIG_IGN)
    signal(SIGTERM, SIG_IGN)
    signal(SIGPIPE, SIG_IGN)
    var sources: [DispatchSourceSignal] = []
    for sig in [SIGINT, SIGTERM] {
        let source = DispatchSource.makeSignalSource(signal: sig, queue: .global())
        source.setEventHandler {
            server.shutdown()
            exit(0)
        }
        source.resume()
        sources.append(source)
    }

    try server.waitUntilClosed()
} catch {
    FileHandle.standardError.write(Data("swirl: \(error)\n".utf8))
    exit(1)
}
