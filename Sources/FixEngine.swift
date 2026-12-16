import Foundation
import CryptoKit

struct FixError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}

struct Bottle: Identifiable, Hashable, Codable {
    let url: URL
    var id: String { url.path }
    var name: String { url.lastPathComponent }
    var root: URL { url.deletingLastPathComponent() }
}

struct GameLocation: Identifiable, Hashable {
    let folder: URL
    let bottle: Bottle?
    var id: String { folder.path + (bottle?.id ?? "") }
}

struct Installation: Codable {
    var version = 1
    let gamePath: String
    let bottlePath: String
    let crossOverPath: String
    let installedHash: String
    let originalDLLHash: String?
    let originalOverride: String?
    let installedAt: Date
    var complete: Bool
}

struct CommandResult {
    let code: Int32
    let output: String
}

enum Files {
    static let fm = FileManager.default
    static func hash(_ url: URL) throws -> String {
        SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
    }
    static func exists(_ url: URL) -> Bool { fm.fileExists(atPath: url.path) }
    static func canonical(_ url: URL) -> URL { url.standardizedFileURL.resolvingSymlinksInPath() }
    static func text(_ url: URL) -> String { (try? String(contentsOf: url, encoding: .utf8)) ?? "" }
    static func matches(_ pattern: String, _ text: String) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        return re.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match in
            (0..<match.numberOfRanges).map { i in
                Range(match.range(at: i), in: text).map { String(text[$0]) } ?? ""
            }
        }
    }
    static func copyReplacing(_ from: URL, _ to: URL) throws {
        let temporary = to.deletingLastPathComponent().appendingPathComponent(".y6fix-" + UUID().uuidString)
        try fm.copyItem(at: from, to: temporary)
        defer { try? fm.removeItem(at: temporary) }
        // rename is atomic and preserves the original file until the copy is complete.
        guard rename(temporary.path, to.path) == 0 else {
            throw FixError("Couldn’t write to the game folder. Check that the drive is connected and writable.")
        }
    }
}

struct WineRunner {
    let crossOver: URL
    let bottle: Bottle
    let logFolder: URL
    var wine: URL { crossOver.appendingPathComponent("Contents/SharedSupport/CrossOver/bin/wine") }

    func run(_ arguments: [String], accepted: Set<Int32> = [0]) throws -> CommandResult {
        try Files.fm.createDirectory(at: logFolder, withIntermediateDirectories: true)
        let capture = logFolder.appendingPathComponent("command-" + UUID().uuidString + ".log")
        Files.fm.createFile(atPath: capture.path, contents: nil)
        let handle = try FileHandle(forWritingTo: capture)
        let process = Process()
        process.executableURL = wine
        process.arguments = ["--bottle", bottle.name, "--no-update", "--no-gui"] + arguments
        var environment = ProcessInfo.processInfo.environment
        // A launcher must never inherit a different, already-initialized Wine environment.
        for key in ["CX_INITIALIZED", "CX_BOTTLE", "CX_ROOT", "WINEPREFIX", "WINELOADER", "WINESERVER", "WINEDLLPATH", "WINEDLLOVERRIDES", "CX_LOG", "CX_DEBUGMSG", "WINEDEBUG"] {
            environment.removeValue(forKey: key)
        }
        environment["CX_BOTTLE_PATH"] = bottle.root.path
        process.environment = environment
        process.standardOutput = handle
        process.standardError = handle
        try process.run()
        DispatchQueue.global().asyncAfter(deadline: .now() + 40) {
            if process.isRunning { process.terminate() }
        }
        process.waitUntilExit()
        try? handle.close()
        let output = Files.text(capture)
        try? Files.fm.removeItem(at: capture)
        if !accepted.contains(process.terminationStatus) {
            let details = logFolder.appendingPathComponent("last-error.log")
            try? output.write(to: details, atomically: true, encoding: .utf8)
            throw FixError("CrossOver couldn’t complete this step. Quit the game and try again. Details are in \(details.path).")
        }
        return CommandResult(code: process.terminationStatus, output: output)
    }

    func ensureGameClosed() throws {
        let result = try run(["tasklist", "/fi", "IMAGENAME eq Yakuza6.exe", "/nh"])
        if !Files.matches(#"(?m)^\s*Yakuza6\.exe\s+\d+"#, result.output).isEmpty {
            throw FixError("Quit Yakuza 6, then try again. Steam can stay open.")
        }
    }

    static let key = #"HKEY_CURRENT_USER\Software\Wine\AppDefaults\Yakuza6.exe\DllOverrides"#
    func overrideValue() throws -> String? {
        let result = try run(["reg.exe", "query", Self.key, "/v", "dinput8"], accepted: [0, 1])
        if result.code == 1 { return nil }
        guard let row = Files.matches(#"(?m)^\s*dinput8\s+REG_SZ\s+([^\r\n]*)"#, result.output).first else {
            throw FixError("The game already has a DLL override in an unsupported format. Nothing was changed.")
        }
        return row[1].trimmingCharacters(in: .whitespaces)
    }
    func setOverride(_ value: String?) throws {
        if let value = value {
            _ = try run(["reg.exe", "add", Self.key, "/v", "dinput8", "/t", "REG_SZ", "/d", value, "/f"])
        } else {
            _ = try run(["reg.exe", "delete", Self.key, "/v", "dinput8", "/f"], accepted: [0, 1])
        }
    }
}

enum Discovery {
    static var home: URL { Files.fm.homeDirectoryForCurrentUser }
    static func crossOverApps() -> [URL] {
        let names = ["CrossOver Preview.app", "CrossOver.app"]
        let roots = [home.appendingPathComponent("Applications"), URL(fileURLWithPath: "/Applications")]
        return names.flatMap { name in roots.map { $0.appendingPathComponent(name) } }.filter {
            Files.exists($0.appendingPathComponent("Contents/SharedSupport/CrossOver/bin/wine")) &&
            Files.exists($0.appendingPathComponent("Contents/SharedSupport/CrossOver/lib/dxmt"))
        }
    }
    static func bottles() -> [Bottle] {
        let support = home.appendingPathComponent("Library/Application Support/CrossOver")
        var roots = [support.appendingPathComponent("Bottles")]
        let config = Files.text(support.appendingPathComponent("CrossOver.conf"))
        for row in Files.matches(#"(?m)^\s*"BottlePath"\s*=\s*"([^"]+)""#, config) {
            for path in row[1].components(separatedBy: ":") {
                let expanded = path.replacingOccurrences(of: "${HOME}", with: home.path)
                roots.append(URL(fileURLWithPath: (expanded as NSString).expandingTildeInPath))
            }
        }
        var found = Set<String>()
        return roots.flatMap { (try? Files.fm.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? [] }
            .filter { url in
                let conf = Files.text(url.appendingPathComponent("cxbottle.conf"))
                return Files.exists(url.appendingPathComponent("cxbottle.conf")) &&
                    !conf.contains("\"WineArch\" = \"arm64\"") && found.insert(Files.canonical(url).path).inserted
            }.map { Bottle(url: Files.canonical($0)) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    static func steamFolder(_ bottle: Bottle) -> URL? {
        let candidates = ["drive_c/Program Files (x86)/Steam", "drive_c/Program Files/Steam"]
        return candidates.map { bottle.url.appendingPathComponent($0) }.first { Files.exists($0.appendingPathComponent("steam.exe")) }
    }
    static func unixPath(_ path: String, bottle: Bottle) -> URL? {
        let path = path.replacingOccurrences(of: "\\\\", with: "\\")
        if path.hasPrefix("/") { return URL(fileURLWithPath: path) }
        guard path.count >= 3, path[path.index(after: path.startIndex)] == ":" else { return nil }
        let letter = path.prefix(1).lowercased()
        let device = bottle.url.appendingPathComponent("dosdevices/\(letter):")
        guard Files.exists(device) else { return nil }
        let tail = String(path.dropFirst(3)).replacingOccurrences(of: "\\", with: "/")
        return Files.canonical(device).appendingPathComponent(tail)
    }
    static func libraries(_ bottle: Bottle) -> [URL] {
        guard let steam = steamFolder(bottle) else { return [] }
        var result = [steam]
        let vdf = Files.text(steam.appendingPathComponent("steamapps/libraryfolders.vdf"))
        for row in Files.matches(#""path"\s+"((?:\\.|[^"\\])*)""#, vdf) {
            if let url = unixPath(row[1], bottle: bottle) { result.append(url) }
        }
        return result
    }
    static func gameInLibrary(_ library: URL) -> URL? {
        let apps = library.appendingPathComponent("steamapps")
        let manifest = Files.text(apps.appendingPathComponent("appmanifest_1388590.acf"))
        guard let install = Files.matches(#""installdir"\s+"([^"]+)""#, manifest).first else { return nil }
        let folder = apps.appendingPathComponent("common").appendingPathComponent(install[1])
        return Files.exists(folder.appendingPathComponent("Yakuza6.exe")) ? Files.canonical(folder) : nil
    }
    static func games(in bottles: [Bottle]) -> [GameLocation] {
        var games: [GameLocation] = []
        var seen = Set<String>()
        for bottle in bottles {
            for library in libraries(bottle) {
                if let folder = gameInLibrary(library) {
                    let game = GameLocation(folder: folder, bottle: bottle)
                    if seen.insert(game.id).inserted { games.append(game) }
                }
            }
        }
        // Check conventional external Steam libraries without crawling the drive.
        let volumes = (try? Files.fm.contentsOfDirectory(at: URL(fileURLWithPath: "/Volumes"), includingPropertiesForKeys: nil)) ?? []
        for volume in volumes {
            for relative in ["SteamLibrary", "Steam PC", ""] {
                let library = relative.isEmpty ? volume : volume.appendingPathComponent(relative)
                if let folder = gameInLibrary(library), !games.contains(where: { $0.folder == folder }) {
                    games.append(GameLocation(folder: folder, bottle: nil))
                }
            }
        }
        return games
    }
    static func validateGame(_ selection: URL) throws -> URL {
        let folder = selection.pathExtension.lowercased() == "exe" ? selection.deletingLastPathComponent() : selection
        let exe = folder.appendingPathComponent("Yakuza6.exe")
        guard Files.exists(exe), Files.exists(folder.appendingPathComponent("qcpuchk.dll")),
              Files.exists(folder.appendingPathComponent("steam_api64.dll")), Files.exists(folder.appendingPathComponent("data")) else {
            throw FixError("Choose the Yakuza 6 folder that contains Yakuza6.exe and the data folder.")
        }
        let handle = try FileHandle(forReadingFrom: exe)
        defer { try? handle.close() }
        let head = try handle.read(upToCount: 4096) ?? Data()
        guard head.count >= 64, head[0] == 0x4d, head[1] == 0x5a else { throw FixError("This isn’t a Windows Yakuza 6 executable.") }
        let offset = Int(head[60]) | Int(head[61]) << 8 | Int(head[62]) << 16 | Int(head[63]) << 24
        guard offset >= 64, offset < 16 * 1024 * 1024 else { throw FixError("The game executable has an invalid header.") }
        try handle.seek(toOffset: UInt64(offset))
        let pe = try handle.read(upToCount: 6) ?? Data()
        guard pe == Data([0x50, 0x45, 0, 0, 0x64, 0x86]) else { throw FixError("This fix supports the Windows x86-64 version of Yakuza 6.") }
        return Files.canonical(folder)
    }
}

struct FixEngine {
    let payload: URL
    let support: URL
    let runner: WineRunner
    let game: URL
    var target: URL { game.appendingPathComponent("dinput8.dll") }
    var recordFolder: URL {
        let key = Data(Files.canonical(game).path.utf8)
        let id = SHA256.hash(data: key).map { String(format: "%02x", $0) }.joined()
        return support.appendingPathComponent("Backups").appendingPathComponent(id)
    }
    var manifest: URL { recordFolder.appendingPathComponent("installation.json") }
    var backup: URL { recordFolder.appendingPathComponent("original-dinput8.dll") }
    func record() throws -> Installation? {
        if !Files.exists(manifest) { return nil }
        return try JSONDecoder().decode(Installation.self, from: Data(contentsOf: manifest))
    }
    func save(_ record: Installation) throws {
        try Files.fm.createDirectory(at: recordFolder, withIntermediateDirectories: true)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(record).write(to: manifest, options: .atomic)
    }
    func isInstalled() -> Bool {
        guard let record = try? record(), record.complete, record.bottlePath == runner.bottle.id else { return false }
        return (try? Files.hash(target)) == record.installedHash
    }
    func apply() throws {
        _ = try Discovery.validateGame(game)
        guard Files.exists(payload) else { throw FixError("The app’s fix file is missing. Download a fresh copy of the app.") }
        try runner.ensureGameClosed()
        if let old = try record() {
            guard old.bottlePath == runner.bottle.id else {
                throw FixError("This game was fixed using the \(URL(fileURLWithPath: old.bottlePath).lastPathComponent) bottle. Select that bottle to manage or undo the fix.")
            }
            if old.complete && (try? Files.hash(target)) == old.installedHash {
                // Reapplying must never replace the original backup.
                try runner.setOverride("native,builtin")
                return
            }
            throw FixError("This installation changed after the fix was applied. Use Undo Fix before applying it again.")
        }
        let originalOverride = try runner.overrideValue()
        let originalHash = Files.exists(target) ? try Files.hash(target) : nil
        try Files.fm.createDirectory(at: recordFolder, withIntermediateDirectories: true)
        if originalHash != nil { try Files.fm.copyItem(at: target, to: backup) }
        var installation = Installation(gamePath: game.path, bottlePath: runner.bottle.id,
            crossOverPath: runner.crossOver.path, installedHash: try Files.hash(payload),
            originalDLLHash: originalHash, originalOverride: originalOverride, installedAt: Date(), complete: false)
        try save(installation)
        do {
            try Files.copyReplacing(payload, target)
            try runner.setOverride("native,builtin")
            installation.complete = true
            try save(installation)
        } catch {
            // Keep the journal and backup if rollback fails, so Undo can recover it.
            if (try? rollback(installation)) != nil { try? Files.fm.removeItem(at: recordFolder) }
            throw error
        }
    }
    private func rollback(_ installation: Installation) throws {
        if let originalHash = installation.originalDLLHash {
            guard (try? Files.hash(backup)) == originalHash else { throw FixError("The original DLL backup is missing or has changed.") }
            try Files.copyReplacing(backup, target)
        } else if Files.exists(target) {
            try Files.fm.removeItem(at: target)
        }
        try runner.setOverride(installation.originalOverride)
    }
    func undo() throws {
        try runner.ensureGameClosed()
        guard let installation = try record() else { throw FixError("There is no fix to undo for this game and bottle.") }
        guard installation.bottlePath == runner.bottle.id else { throw FixError("Select the bottle used to apply this fix before undoing it.") }
        let currentHash = try? Files.hash(target)
        guard currentHash == nil || currentHash == installation.installedHash || currentHash == installation.originalDLLHash else {
            throw FixError("dinput8.dll changed after installation. It was left untouched. Your original backup is at \(backup.path).")
        }
        let currentOverride = try runner.overrideValue()
        guard currentOverride == "native,builtin" || currentOverride == installation.originalOverride else {
            throw FixError("The game’s DLL override changed after installation. It was left untouched; your backup is still available.")
        }
        try rollback(installation)
        try Files.fm.removeItem(at: recordFolder)
    }
    func play() throws {
        guard isInstalled() else { throw FixError("Apply the fix before playing.") }
        try runner.ensureGameClosed()
        guard let steam = Discovery.steamFolder(runner.bottle) else {
            throw FixError("Steam wasn’t found in this bottle. Choose the bottle where you installed Steam.")
        }
        _ = try runner.run(["--no-wait", steam.appendingPathComponent("steam.exe").path, "-silent"])
        Thread.sleep(forTimeInterval: 10)
        _ = try runner.run(["--no-wait", "--dll", "dinput8=n,b", "--env",
            "Y6_CLAMP_SAMPLES=1 CX_GRAPHICS_BACKEND=dxmt ROSETTA_ADVERTISE_AVX=1 WINEMSYNC=1 SteamAppId=1388590 SteamGameId=1388590",
            "--workdir", game.path, game.appendingPathComponent("Yakuza6.exe").path])
    }
}
