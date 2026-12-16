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

@MainActor final class FixModel: ObservableObject {
    @Published var games: [GameLocation] = []
    @Published var bottles: [Bottle] = []
    @Published var game: URL?
    @Published var bottleID = ""
    @Published var crossOver: URL?
    @Published private(set) var activity: FixActivity? = .finding
    var busy: Bool { activity != nil }
    @Published var installed = false
    @Published var error: String?
    @Published private(set) var failedActivity: FixActivity?
    @Published var notice: String?

    let support = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Yakuza6Fix")
    var bottle: Bottle? { bottles.first { $0.id == bottleID } }
    var engine: FixEngine? {
        guard let game = game, let bottle = bottle, let crossOver = crossOver,
              let payload = Bundle.main.url(forResource: "dinput8", withExtension: "dll") else { return nil }
        return FixEngine(payload: payload, support: support,
            runner: WineRunner(crossOver: crossOver, bottle: bottle, logFolder: support.appendingPathComponent("Logs")), game: game)
    }
    var ready: Bool { engine != nil && !busy }
    var steamAvailable: Bool { bottle.flatMap(Discovery.steamFolder) != nil }
    var otherDLL: Bool {
        guard let game = game else { return false }
        return !installed && Files.exists(game.appendingPathComponent("dinput8.dll"))
    }
    func refresh(preferDetected: Bool = false) {
        activity = .finding
        clearFeedback()
        Task {
            let found = await Task.detached { () -> ([Bottle], [GameLocation], [URL]) in
                let bottles = Discovery.bottles()
                return (bottles, Discovery.games(in: bottles), Discovery.crossOverApps())
            }.value
            bottles = found.0; games = found.1; crossOver = found.2.first
            let defaults = UserDefaults.standard
            if !preferDetected, let saved = defaults.string(forKey: "game"), Files.exists(URL(fileURLWithPath: saved).appendingPathComponent("Yakuza6.exe")) {
                game = URL(fileURLWithPath: saved)
            } else { game = games.first?.folder }
            if !preferDetected, let saved = defaults.string(forKey: "bottle"), bottles.contains(where: { $0.id == saved }) {
                bottleID = saved
            } else { bottleID = games.first(where: { $0.folder == game })?.bottle?.id ?? bottles.first(where: { Discovery.steamFolder($0) != nil })?.id ?? bottles.first?.id ?? "" }
            if let saved = defaults.string(forKey: "crossOver"), Files.exists(URL(fileURLWithPath: saved).appendingPathComponent("Contents/SharedSupport/CrossOver/bin/wine")) {
                crossOver = URL(fileURLWithPath: saved)
            }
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
        if let game = game { UserDefaults.standard.set(game.path, forKey: "game") }
        UserDefaults.standard.set(bottleID, forKey: "bottle")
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
                if let match = games.first(where: { $0.folder == game }), let bottle = match.bottle { bottleID = bottle.id }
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
            let conf = Files.text(url.appendingPathComponent("cxbottle.conf"))
            guard Files.exists(url.appendingPathComponent("cxbottle.conf")), !conf.contains("\"WineArch\" = \"arm64\"") else {
                error = "Choose an Intel CrossOver bottle. ARM bottles haven’t been tested with this fix."; return
            }
            let bottle = Bottle(url: Files.canonical(url))
            if !bottles.contains(bottle) { bottles.append(bottle) }
            bottleID = bottle.id; updateSelection()
        }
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
            MainView().navigationTitle("Yakuza 6 Fix")
        }
            .windowResizability(.contentSize)
            .commands { CommandGroup(replacing: .newItem) { } }
    }
}
