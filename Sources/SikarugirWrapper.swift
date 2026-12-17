import Foundation

struct SikarugirWrapper: Hashable {
    let app: URL
    let prefix: URL
    let launcher: URL

    init?(app: URL) {
        let app = Files.canonical(app)
        guard app.pathExtension.lowercased() == "app",
              let bundle = Bundle(url: app),
              bundle.bundleIdentifier?.localizedCaseInsensitiveContains("sikarugir") == true ||
                Files.exists(app.appendingPathComponent("Contents/Frameworks/SikarugirSdk.framework")),
              let launcher = bundle.executableURL, Files.fm.isExecutableFile(atPath: launcher.path) else { return nil }

        let support = app.appendingPathComponent("Contents/SharedSupport")
        let prefix = support.appendingPathComponent("prefix")
        guard Files.exists(prefix.appendingPathComponent("drive_c")),
              ["wine/bin/wine", "wswine.bundle/bin/wine"].contains(where: {
                  Files.fm.isExecutableFile(atPath: support.appendingPathComponent($0).path)
              }) else { return nil }

        self.app = app
        self.prefix = Files.canonical(prefix)
        self.launcher = launcher
    }

    func runMaintenance(_ command: WineMaintenance, environment: [String: String],
                        logFolder: URL) throws -> CommandResult {
        let directory = prefix.appendingPathComponent("drive_c/Y6CXFix-" + UUID().uuidString)
        try Files.fm.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? Files.fm.removeItem(at: directory) }
        try Files.fm.createDirectory(at: logFolder, withIntermediateDirectories: true)

        let windowsDirectory = "C:\\\(directory.lastPathComponent)"
        let invocation: String
        switch command {
        case .listGame:
            invocation = #"tasklist /fi "IMAGENAME eq Yakuza6.exe" /nh"#
        case .readOverride:
            invocation = "reg.exe query \"\(WineRunner.key)\" /v dinput8"
        case .writeOverride(nil):
            invocation = "reg.exe delete \"\(WineRunner.key)\" /v dinput8 /f"
        case .writeOverride(let value?):
            // A registry import preserves the original value without interpolating it into cmd.exe.
            let bytes = Array((value + "\0").utf16).flatMap { [UInt8(truncatingIfNeeded: $0), UInt8($0 >> 8)] }
            let hex = stride(from: 0, to: bytes.count, by: 24).map { offset in
                bytes[offset..<min(offset + 24, bytes.count)].map { String(format: "%02x", $0) }.joined(separator: ",")
            }.joined(separator: ",\\\r\n  ")
            let registry = "Windows Registry Editor Version 5.00\r\n\r\n[\(WineRunner.key)]\r\n\"dinput8\"=hex(1):\(hex)\r\n"
            let file = Data(("\u{feff}" + registry).utf16.flatMap {
                [UInt8(truncatingIfNeeded: $0), UInt8($0 >> 8)]
            })
            try file.write(to: directory.appendingPathComponent("override.reg"))
            invocation = "reg.exe import \"\(windowsDirectory)\\override.reg\""
        }
        let batch = directory.appendingPathComponent("maintenance.bat")
        let lines = [
            "@echo off",
            "\(invocation) > \"\(windowsDirectory)\\output.txt\" 2>&1",
            "> \"\(windowsDirectory)\\pending.txt\" echo %errorlevel%",
            "move /y \"\(windowsDirectory)\\pending.txt\" \"\(windowsDirectory)\\result.txt\" > nul"
        ]
        try (lines.joined(separator: "\r\n") + "\r\n").write(to: batch, atomically: true, encoding: .ascii)

        let logURL = directory.appendingPathComponent("launcher.log")
        Files.fm.createFile(atPath: logURL.path, contents: nil)
        let log = try FileHandle(forWritingTo: logURL)
        defer { try? log.close() }
        let process = Process()
        process.executableURL = launcher
        process.arguments = ["WSS-installer", batch.path]
        process.environment = environment
        process.standardOutput = log
        process.standardError = log
        try process.run()

        let resultURL = directory.appendingPathComponent("result.txt")
        let outputURL = directory.appendingPathComponent("output.txt")
        let deadline = ProcessInfo.processInfo.systemUptime + 40
        var exitedAt: TimeInterval?
        while ProcessInfo.processInfo.systemUptime < deadline {
            if let code = Int32(Files.text(resultURL).trimmingCharacters(in: .whitespacesAndNewlines)) {
                let output = Files.text(outputURL)
                if command.accepted.contains(code) { return CommandResult(code: code, output: output) }
                break
            }
            // A secondary launcher can exit after handing the command to the active wrapper.
            if !process.isRunning {
                let now = ProcessInfo.processInfo.systemUptime
                let exited = exitedAt ?? now
                exitedAt = exited
                let output = Files.text(logURL)
                if !output.contains("Secondary run") || now - exited > 6 { break }
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        let details = logFolder.appendingPathComponent("last-error.log")
        try? (Files.text(logURL) + "\n" + Files.text(outputURL)).write(to: details, atomically: true, encoding: .utf8)
        throw FixError("Sikarugir couldn’t complete this step. Open the wrapper to verify it starts, then try again. Details are in \(details.path).")
    }

    private func settings() throws -> [String: Any] {
        let data = try Data(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        guard let settings = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw FixError("The Sikarugir wrapper’s settings could not be read.")
        }
        return settings
    }

    private func flag(_ key: String, in settings: [String: Any]) -> Bool? {
        let value = settings[key]
        return (value as? NSNumber)?.boolValue ?? (value as? NSString)?.boolValue
    }

    func checkGraphicsSettings() throws {
        let settings = try settings()
        if flag("D3DMETAL", in: settings) == true || flag("DXVK", in: settings) == true ||
            flag("DXMT", in: settings) == false {
            throw FixError("Select DXMT in the Sikarugir wrapper’s graphics settings, then try again.")
        }
    }

    func steamLaunchScript(steam: URL, in folder: URL) throws -> URL {
        let programFiles = steam.deletingLastPathComponent().lastPathComponent
        let file = folder.appendingPathComponent("launch-steam-\(programFiles).bat")
        try Files.fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let command = "@echo off\r\nstart \"\" \"C:\\\(programFiles)\\Steam\\steam.exe\" -applaunch 1388590\r\n"
        try command.write(to: file, atomically: true, encoding: .ascii)
        return file
    }
}
