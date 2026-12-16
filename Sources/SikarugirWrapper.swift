import Foundation

struct SikarugirWrapper: Hashable {
    let app: URL
    let prefix: URL
    let launcher: URL
    let wine: URL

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
              let wine = ["wine/bin/wine", "wswine.bundle/bin/wine"].map({ support.appendingPathComponent($0) })
                .first(where: { Files.fm.isExecutableFile(atPath: $0.path) }) else { return nil }

        self.app = app
        self.prefix = Files.canonical(prefix)
        self.launcher = launcher
        self.wine = wine
    }

    func wineEnvironment() throws -> [String: String] {
        let frameworks = app.appendingPathComponent("Contents/Frameworks")
        let engine = wine.deletingLastPathComponent().deletingLastPathComponent()
        let libraries = [
            frameworks.appendingPathComponent("moltenvkcx"),
            engine.appendingPathComponent("lib"),
            engine.appendingPathComponent("lib64"),
            frameworks,
            frameworks.appendingPathComponent("GStreamer.framework/Libraries")
        ].map(\.path) + ["/usr/lib", "/usr/libexec", "/usr/lib/system"]
        let settings = try settings()
        return [
            "WINEPREFIX": prefix.path,
            "CX_ROOT": engine.path,
            "PATH": "\(wine.deletingLastPathComponent().path):/usr/bin:/bin:/usr/sbin:/sbin",
            "WINEMSYNC": flag("WINEMSYNC", in: settings) == true ? "1" : "0",
            "WINEESYNC": flag("WINEESYNC", in: settings) == true ? "1" : "0",
            "DYLD_FALLBACK_LIBRARY_PATH": libraries.joined(separator: ":")
        ]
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
