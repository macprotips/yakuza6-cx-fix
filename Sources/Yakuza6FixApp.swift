import SwiftUI
import AppKit

enum FixActivity {
    case finding, applying, removing, launching

    var title: String {
        switch self {
        case .finding: return "Finding game…"
        case .applying: return "Applying fix…"
        case .removing: return "Removing fix…"
        case .launching: return "Starting game…"
        }
    }

    var failureTitle: String {
        switch self {
        case .finding: return "Couldn’t find the game"
        case .applying: return "Couldn’t apply the fix"
        case .removing: return "Couldn’t remove the fix"
        case .launching: return "Couldn’t launch the game"
        }
    }
}

enum FixPlatform: String, CaseIterable {
    case crossOver, sikarugir

    var title: String {
        switch self {
        case .crossOver: return "CrossOver"
        case .sikarugir: return "Sikarugir"
        }
    }

    var setupName: String {
        switch self {
        case .crossOver: return "Bottle"
        case .sikarugir: return "Wrapper"
        }
    }
}

@MainActor final class FixModel: ObservableObject {
    let platform: FixPlatform

    init(platform: FixPlatform) {
        self.platform = platform
    }

    @Published var games: [GameLocation] = []
    @Published var prefixes: [WinePrefix] = []
    @Published var game: URL?
    @Published var prefixID = ""
    @Published var crossOver: URL?
    @Published private(set) var activity: FixActivity? = .finding
    var busy: Bool { activity != nil }
    @Published var installed = false
    @Published var error: String?
    @Published private(set) var failedActivity: FixActivity?
    @Published var notice: String?

    let support = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Yakuza6Fix")
    var prefix: WinePrefix? { prefixes.first { $0.id == prefixID } }
    var engine: FixEngine? {
        guard let game, let prefix, platform == .sikarugir || crossOver != nil,
              let payload = Bundle.main.url(forResource: "dinput8", withExtension: "dll") else { return nil }
        return FixEngine(payload: payload, support: support,
            runner: WineRunner(prefix: prefix, crossOver: crossOver, logFolder: support.appendingPathComponent("Logs")), game: game)
    }
    var ready: Bool { engine != nil && !busy }
    var steamAvailable: Bool { prefix.flatMap(Discovery.steamFolder) != nil }
    var otherDLL: Bool {
        guard let game = game else { return false }
        return !installed && Files.exists(game.appendingPathComponent("dinput8.dll"))
    }
    private var gameKey: String { "game.\(platform.rawValue)" }
    private var setupKey: String { "prefix.\(platform.rawValue)" }

    func refresh(preferDetected: Bool = false) {
        activity = .finding
        clearFeedback()
        let defaults = UserDefaults.standard
        let platform = platform
        let previousSetup = defaults.string(forKey: "bottle")
        let savedSetup = defaults.string(forKey: setupKey) ?? previousSetup
        let savedWrapper = defaults.string(forKey: "sikarugirWrapper")
        let savedApp = defaults.string(forKey: "crossOver")
        let savedGame = defaults.string(forKey: gameKey)
        let previousGame = defaults.string(forKey: "game")

        Task {
            let found = await Task.detached { () -> ([WinePrefix], [GameLocation], URL?) in
                var prefixes: [WinePrefix]
                var app: URL?
                switch platform {
                case .crossOver:
                    prefixes = Discovery.crossOverBottles()
                    if let savedSetup, !savedSetup.isEmpty,
                       let bottle = Discovery.crossOverBottle(URL(fileURLWithPath: savedSetup)),
                       !prefixes.contains(where: { $0.id == bottle.id }) {
                        prefixes.append(bottle)
                    }
                    if let savedApp, Files.exists(URL(fileURLWithPath: savedApp)
                        .appendingPathComponent("Contents/SharedSupport/CrossOver/bin/wine")) {
                        app = URL(fileURLWithPath: savedApp)
                    } else {
                        app = Discovery.crossOverApps().first
                    }
                case .sikarugir:
                    prefixes = Discovery.sikarugirWrappers()
                    if let savedWrapper, let wrapper = SikarugirWrapper(app: URL(fileURLWithPath: savedWrapper)),
                       !prefixes.contains(where: { $0.id == wrapper.prefix.path }) {
                        prefixes.append(WinePrefix(url: wrapper.prefix, wrapper: wrapper))
                    }
                }
                return (prefixes, Discovery.games(in: prefixes), app)
            }.value
            prefixes = found.0
            games = found.1
            crossOver = found.2

            let saved = preferDetected ? nil : prefixes.first { $0.id == savedSetup }
            let legacyGame = prefixes.contains(where: { $0.id == previousSetup }) ? previousGame : nil
            if !preferDetected, let path = savedGame ?? legacyGame,
               Files.exists(URL(fileURLWithPath: path).appendingPathComponent("Yakuza6.exe")) {
                game = URL(fileURLWithPath: path)
            } else {
                game = saved.flatMap { setup in games.first(where: { $0.prefix?.id == setup.id })?.folder }
                    ?? games.first?.folder
            }
            prefixID = saved?.id
                ?? games.first(where: { $0.folder.path == game?.path })?.prefix?.id
                ?? prefixes.first(where: { Discovery.steamFolder($0) != nil })?.id
                ?? prefixes.first?.id ?? ""
            updateSelection()
            activity = nil
        }
    }
    func clearFeedback() {
        error = nil
        failedActivity = nil
        notice = nil
    }
    func updateSelection() {
        installed = engine?.isInstalled() ?? false
        UserDefaults.standard.set(game?.path, forKey: gameKey)
        UserDefaults.standard.set(prefixID, forKey: setupKey)
        if let crossOver = crossOver { UserDefaults.standard.set(crossOver.path, forKey: "crossOver") }
    }
    func chooseGame() {
        let panel = NSOpenPanel()
        panel.title = "Choose Yakuza 6"
        panel.message = "Select the folder containing Yakuza6.exe, or select Yakuza6.exe itself."
        panel.canChooseDirectories = true; panel.canChooseFiles = true; panel.allowsMultipleSelection = false
        panel.prompt = "Choose Game"
        panel.directoryURL = game
        if panel.runModal() == .OK, let url = panel.url {
            clearFeedback()
            do {
                game = try Discovery.validateGame(url)
                let matches = games.filter { $0.folder.path == game?.path }
                if !matches.contains(where: { $0.prefix?.id == prefixID }),
                   let detected = matches.first?.prefix {
                    prefixID = detected.id
                }
                updateSelection()
            } catch { self.error = error.localizedDescription }
        }
    }
    func chooseBottle() {
        let panel = NSOpenPanel()
        panel.title = "Choose CrossOver Bottle"; panel.message = "Select the Intel bottle folder containing cxbottle.conf."
        panel.canChooseDirectories = true; panel.canChooseFiles = false
        panel.directoryURL = Discovery.home.appendingPathComponent("Library/Application Support/CrossOver/Bottles")
        panel.prompt = "Choose Bottle"
        if panel.runModal() == .OK, let url = panel.url {
            clearFeedback()
            guard let prefix = Discovery.crossOverBottle(url) else {
                error = "Choose an Intel CrossOver bottle."
                return
            }
            select(prefix)
        }
    }
    func chooseWrapper() {
        let panel = NSOpenPanel()
        panel.title = "Choose Sikarugir Wrapper"
        panel.message = "Select the wrapper app where you installed Steam."
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.directoryURL = Discovery.home.appendingPathComponent("Applications/Sikarugir")
        panel.prompt = "Choose Wrapper"
        if panel.runModal() == .OK, let url = panel.url {
            clearFeedback()
            guard let wrapper = SikarugirWrapper(app: url) else {
                error = "Choose a Sikarugir wrapper app with its Wine engine and Windows drive."
                return
            }
            UserDefaults.standard.set(wrapper.app.path, forKey: "sikarugirWrapper")
            select(WinePrefix(url: wrapper.prefix, wrapper: wrapper))
        }
    }

    func select(_ prefix: WinePrefix) {
        if !prefixes.contains(where: { $0.id == prefix.id }) { prefixes.append(prefix) }
        prefixID = prefix.id
        let locations = Discovery.gameFolders(in: prefix)
        if let found = locations.first, !locations.contains(where: { $0.path == game?.path }) { game = found }
        clearFeedback()
        updateSelection()
    }

    func chooseCrossOver() {
        let panel = NSOpenPanel()
        panel.title = "Choose CrossOver"; panel.message = "Choose CrossOver Preview or CrossOver with DXMT installed."
        panel.canChooseDirectories = false; panel.canChooseFiles = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications"); panel.prompt = "Choose CrossOver"
        if panel.runModal() == .OK, let url = panel.url {
            clearFeedback()
            guard Files.exists(url.appendingPathComponent("Contents/SharedSupport/CrossOver/bin/wine")),
                  Files.exists(url.appendingPathComponent("Contents/SharedSupport/CrossOver/lib/dxmt")) else {
                error = "Choose a CrossOver app that includes DXMT."; return
            }
            crossOver = url; updateSelection()
        }
    }
    func perform(_ action: FixActivity) {
        guard !busy, let engine = engine else { return }
        clearFeedback()
        activity = action
        Task {
            do {
                try await Task.detached {
                    switch action {
                    case .applying: try engine.apply()
                    case .removing: try engine.undo()
                    case .launching: try engine.play()
                    case .finding: break
                    }
                }.value
                updateSelection()
                if action == .removing { notice = "Original settings restored." }
                if action == .launching { notice = "Game launch requested." }
            } catch {
                updateSelection()
                failedActivity = action
                self.error = error.localizedDescription
            }
            activity = nil
        }
    }
}

@main struct Yakuza6FixApp: App {
    init() {
        if CommandLine.arguments.contains("--self-test") {
            do { try SelfTests.run(); exit(0) }
            catch { fputs("FAIL: \(error)\n", stderr); exit(1) }
        }
        if let icon = Bundle.main.url(forResource: "FighterIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: icon) {
            NSApplication.shared.applicationIconImage = image
        }
    }
    var body: some Scene {
        Window("Yakuza 6 Fix", id: "main") {
            PlatformFlow()
        }
            .windowResizability(.contentSize)
            .commands { CommandGroup(replacing: .newItem) { } }
    }
}
