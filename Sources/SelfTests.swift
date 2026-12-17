import Foundation

enum SelfTests {
    static func check(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        if try !condition() { throw FixError(message) }
    }
    static func run() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("y6fix-test-" + UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let game = root.appendingPathComponent("Game")
        let bottle = WinePrefix(url: root.appendingPathComponent("Bottles/Test Bottle"))
        let app = root.appendingPathComponent("CrossOver Preview.app")
        let bin = app.appendingPathComponent("Contents/SharedSupport/CrossOver/bin")
        for folder in [game.appendingPathComponent("data"), bottle.url, bin] {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        var pe = Data(repeating: 0, count: 256)
        pe[0] = 0x4d; pe[1] = 0x5a; pe[60] = 128
        pe.replaceSubrange(128..<134, with: [0x50, 0x45, 0, 0, 0x64, 0x86])
        try pe.write(to: game.appendingPathComponent("Yakuza6.exe"))
        for name in ["qcpuchk.dll", "steam_api64.dll"] { try Data().write(to: game.appendingPathComponent(name)) }
        let payload = root.appendingPathComponent("payload.dll")
        try Data("new-fix".utf8).write(to: payload)
        let script = #"""
        #!/bin/zsh
        set -eu
        ROOT="${0:A:h}"
        shift 4
        if [[ "$1" == tasklist ]]; then
          if [[ -f "$ROOT/running" ]]; then print 'Yakuza6.exe 123 Console 1 0 K'; fi
          exit 0
        fi
        [[ "$1" == reg.exe ]] || exit 90
        case "$2" in
          query)
            [[ -f "$ROOT/override" ]] || exit 1
            print "    dinput8    REG_SZ    $(cat "$ROOT/override")" ;;
          add)
            if [[ -f "$ROOT/fail-add" ]]; then rm "$ROOT/fail-add"; exit 2; fi
            while [[ "$1" != /d ]]; do shift; done
            print -rn -- "$2" > "$ROOT/override" ;;
          delete) rm -f "$ROOT/override" ;;
          *) exit 91 ;;
        esac
        """#
        let wine = bin.appendingPathComponent("wine")
        try script.write(to: wine, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: wine.path)
        let override = bin.appendingPathComponent("override")
        let target = game.appendingPathComponent("dinput8.dll")
        let support = root.appendingPathComponent("Support")
        let runner = WineRunner(prefix: bottle, crossOver: app, logFolder: support.appendingPathComponent("Logs"))
        let engine = FixEngine(payload: payload, support: support, runner: runner, game: game)
        try Data("original-mod".utf8).write(to: target)
        try "builtin".write(to: override, atomically: true, encoding: .utf8)
        let originalHash = try Files.hash(target)

        try engine.apply()
        try check(engine.isInstalled(), "Apply did not report installed")
        try check(Files.hash(target) == Files.hash(payload), "Payload copy mismatch")
        try check(Files.hash(engine.backup) == originalHash, "Original mod was not backed up")
        try check(runner.overrideValue() == "native,builtin", "Game-specific override missing")
        try engine.apply()
        try check(Files.hash(engine.backup) == originalHash, "Reapply overwrote the original backup")
        print("PASS apply, existing-mod backup, registry override, idempotent reapply")

        let other = FixEngine(payload: payload, support: support,
            runner: WineRunner(prefix: WinePrefix(url: root.appendingPathComponent("Other Bottle")), crossOver: app, logFolder: runner.logFolder), game: game)
        do { try other.apply(); throw FixError("Second bottle should not replace the first backup") }
        catch let error as FixError { try check(error.message.contains("fixed using"), "Wrong multi-bottle protection") }
        try engine.undo()
        try check(Files.hash(target) == originalHash, "Undo did not restore original DLL")
        try check(runner.overrideValue() == "builtin", "Undo did not restore previous override")
        try check(!Files.exists(engine.manifest), "Undo left an active installation record")
        print("PASS multi-bottle ownership and full undo")

        try fm.removeItem(at: target); try fm.removeItem(at: override)
        try engine.apply(); try engine.undo()
        try check(!Files.exists(target), "Undo did not remove newly added DLL")
        try check(runner.overrideValue() == nil, "Undo did not restore absent override")
        print("PASS apply and undo with no existing DLL or override")

        try Data("original-mod".utf8).write(to: target)
        try "builtin".write(to: override, atomically: true, encoding: .utf8)
        try Data().write(to: bin.appendingPathComponent("fail-add"))
        do { try engine.apply(); throw FixError("Expected registry failure") }
        catch { try check(!Files.exists(engine.manifest), "Rollback left active record") }
        try check(Files.hash(target) == originalHash, "Failure did not roll back DLL")
        try check(runner.overrideValue() == "builtin", "Failure did not roll back override")
        print("PASS rollback after registry failure")

        try Data().write(to: bin.appendingPathComponent("running"))
        do { try engine.apply(); throw FixError("Running-game guard failed") }
        catch let error as FixError { try check(error.message.contains("Quit Yakuza"), "Wrong running-game guard") }
        try check(Files.hash(target) == originalHash, "Running game was modified")
        try fm.removeItem(at: bin.appendingPathComponent("running"))
        try engine.apply()
        try Data("new-user-mod".utf8).write(to: target)
        do { try engine.undo(); throw FixError("Changed-file guard failed") }
        catch let error as FixError { try check(error.message.contains("changed after"), "Wrong changed-file guard") }
        try check(Files.text(target) == "new-user-mod", "Undo overwrote a newer user modification")
        print("PASS running-game protection and changed-file protection")

        let library = root.appendingPathComponent("Volume/SteamLibrary")
        let common = library.appendingPathComponent("steamapps/common")
        let steam = bottle.url.appendingPathComponent("drive_c/Program Files (x86)/Steam")
        try fm.createDirectory(at: common, withIntermediateDirectories: true)
        try fm.createDirectory(at: steam.appendingPathComponent("steamapps"), withIntermediateDirectories: true)
        try fm.createDirectory(at: bottle.url.appendingPathComponent("dosdevices"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: bottle.url.appendingPathComponent("dosdevices/i:"), withDestinationURL: root.appendingPathComponent("Volume"))
        try fm.createSymbolicLink(at: common.appendingPathComponent("Yakuza 6"), withDestinationURL: game)
        try Data().write(to: steam.appendingPathComponent("steam.exe"))
        try #""libraryfolders" { "1" { "path" "I:\\SteamLibrary" } }"#.write(to: steam.appendingPathComponent("steamapps/libraryfolders.vdf"), atomically: true, encoding: .utf8)
        try #""AppState" { "installdir" "Yakuza 6" }"#.write(to: library.appendingPathComponent("steamapps/appmanifest_1388590.acf"), atomically: true, encoding: .utf8)
        try check(Discovery.libraries(bottle).contains(where: { Files.canonical($0).path == Files.canonical(library).path }), "Windows Steam-library path was not resolved")
        try check(Discovery.games(in: [bottle]).contains(where: { $0.folder.path == Files.canonical(game).path }), "Steam manifest detection failed")
        try check(Discovery.validateGame(game.appendingPathComponent("Yakuza6.exe")).path == Files.canonical(game).path, "Manual executable selection failed")
        let wrapperApp = root.appendingPathComponent("Steam Test.app")
        let contents = wrapperApp.appendingPathComponent("Contents")
        let wrapperBin = contents.appendingPathComponent("SharedSupport/wine/bin")
        let macOS = contents.appendingPathComponent("MacOS")
        let wrapperPrefix = contents.appendingPathComponent("SharedSupport/prefix")
        let wrappedSteam = wrapperPrefix.appendingPathComponent("drive_c/Program Files (x86)/Steam")
        let mappedDrives = wrapperPrefix.appendingPathComponent("dosdevices")
        for folder in [wrapperBin, macOS, wrappedSteam.appendingPathComponent("steamapps"), mappedDrives] {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        let info: [String: Any] = [
            "CFBundleIdentifier": "com.SikarugirNavyWrapper.SteamTest",
            "CFBundleExecutable": "launcher",
            "CFBundlePackageType": "APPL"
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: contents.appendingPathComponent("Info.plist"))
        let launcher = macOS.appendingPathComponent("launcher")
        let wrapperLauncher = #"""
        #!/bin/zsh
        set -eu
        [[ "$1" == WSS-installer && -z "${CX_BOTTLE_PATH:-}" ]] || exit 90
        [[ "${2:t}" == maintenance.bat ]] || exit 0
        root="${0:A:h:h}"
        folder="${2:h}"
        [[ "${folder:h}" -ef "$root/SharedSupport/prefix/drive_c" ]] || exit 91
        [[ ! -f "$root/fail-maintenance" ]] || exit 0
        body=$(<"$2")
        result=0
        case "$body" in
          *tasklist*) : ;;
          *"reg.exe query"*)
            if [[ -f "$root/override" ]]; then
                print "    dinput8    REG_SZ    $(cat "$root/override")" > "$folder/output.txt"
            else
                result=1
            fi ;;
          *"reg.exe import"*)
            [[ -s "$folder/override.reg" ]] || exit 92
            print -rn -- "native,builtin" > "$root/override" ;;
          *"reg.exe delete"*) rm -f "$root/override" ;;
          *) exit 93 ;;
        esac
        print "$result" > "$folder/result.txt"
        """#
        try wrapperLauncher.write(to: launcher, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: launcher.path)
        let wrappedWine = wrapperBin.appendingPathComponent("wine")
        try "#!/bin/sh\nexit 89\n".write(to: wrappedWine, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: wrappedWine.path)
        try fm.copyItem(at: steam.appendingPathComponent("steam.exe"), to: wrappedSteam.appendingPathComponent("steam.exe"))
        try fm.copyItem(at: steam.appendingPathComponent("steamapps/libraryfolders.vdf"),
                        to: wrappedSteam.appendingPathComponent("steamapps/libraryfolders.vdf"))
        try fm.createSymbolicLink(at: mappedDrives.appendingPathComponent("i:"), withDestinationURL: root.appendingPathComponent("Volume"))
        let wrappers = Discovery.sikarugirWrappers(in: [root, root])
        try check(wrappers.count == 1, "Sikarugir discovery missed or duplicated the wrapper")
        let wrapped = wrappers[0]
        try check(Discovery.gameFolders(in: wrapped).contains(Files.canonical(game)), "Sikarugir Steam-library discovery failed")
        let wrappedRunner = WineRunner(prefix: wrapped, crossOver: nil, logFolder: runner.logFolder)
        let wrappedEngine = FixEngine(payload: payload, support: root.appendingPathComponent("Wrapper Support"), runner: wrappedRunner, game: game)
        let failMaintenance = contents.appendingPathComponent("fail-maintenance")
        try Data().write(to: failMaintenance)
        do { try wrappedRunner.ensureGameClosed(); throw FixError("Expected a failed wrapper command") }
        catch let error as FixError { try check(error.message.contains("couldn’t complete"), "Missing wrapper command result was accepted") }
        try fm.removeItem(at: failMaintenance)
        try wrappedEngine.apply()
        try check(wrappedRunner.overrideValue() == "native,builtin", "Sikarugir registry override missing")
        try wrappedEngine.play()
        let launchScript = Files.text(runner.logFolder.appendingPathComponent("launch-steam-Program Files (x86).bat"))
        try check(launchScript.contains("-applaunch 1388590"), "Sikarugir did not request the game from Steam")
        try wrappedEngine.undo()
        try check(wrappedRunner.overrideValue() == nil, "Sikarugir registry override was not removed")
        try check(Files.text(target) == "new-user-mod", "Sikarugir undo did not restore the original DLL")
        print("PASS Sikarugir wrapper discovery, Steam launch request, apply and undo without CrossOver")

        pe[132] = 0xaa; try pe.write(to: game.appendingPathComponent("Yakuza6.exe"))
        do { _ = try Discovery.validateGame(game); throw FixError("Wrong executable architecture accepted") }
        catch let error as FixError { try check(error.message.contains("x86-64"), "Wrong executable validation error") }
        print("PASS Steam discovery, external-drive mapping, manual selection, executable validation")
        print("All installer tests passed. No real bottles or game files were changed.")
    }
}
