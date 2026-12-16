import AppKit
import SwiftUI

struct PlatformFlow: View {
    @State private var platform: FixPlatform?

    var body: some View {
        Group {
            if let platform {
                MainView(platform: platform) { self.platform = nil }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text("How do you run Yakuza 6?")
                        .font(.system(size: 15, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    VStack(spacing: 0) {
                        ForEach(Array(FixPlatform.allCases.enumerated()), id: \.element) { index, choice in
                            if index > 0 { Divider().padding(.leading, 14) }
                            PlatformRow(platform: choice) { platform = choice }
                        }
                    }
                    .background(Color.primary.opacity(0.04))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.08)))
                }
                .padding(20)
                .frame(width: 420)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct PlatformRow: View {
    let platform: FixPlatform
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                Text(platform.title)
                    .font(.system(size: 14, weight: .semibold))
                Text("Steam \(platform.setupName.lowercased())")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(hovering ? Color.primary.opacity(0.05) : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(platform.title)
        .accessibilityHint("Open the \(platform.title) setup")
    }
}

struct MainView: View {
    @StateObject private var model: FixModel
    let onBack: () -> Void

    init(platform: FixPlatform, onBack: @escaping () -> Void) {
        _model = StateObject(wrappedValue: FixModel(platform: platform))
        self.onBack = onBack
    }
    @State private var artwork: NSImage?
    @State private var showErrorDetails = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let green = Color(nsColor: .systemGreen)

    var body: some View {
        VStack(spacing: 16) {
            navigationRow
            VStack(spacing: 12) {
                setupPanel
                statusPanel
            }
            actions
        }
        .padding(20)
        .frame(width: 540)
        .onAppear { model.refresh() }
        .task(id: model.game) {
            artwork = nil
            guard let game = model.game else { return }
            let data = await Task.detached(priority: .utility) { GameArtwork.iconData(in: game) }.value
            guard !Task.isCancelled else { return }
            artwork = data.flatMap(NSImage.init(data:))
        }
        .alert(model.failedActivity?.failureTitle ?? "Couldn’t complete the selection", isPresented: $showErrorDetails) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(model.error ?? "")
        }
    }

    private var navigationRow: some View {
        HStack {
            Button(action: onBack) {
                Label("Platforms", systemImage: "chevron.left")
            }
            .disabled(model.busy)
            .help("Return to platform selection")
            Spacer()
            Text(model.platform.title)
                .font(.system(size: 13, weight: .semibold))
        }
    }

    private var setupPanel: some View {
        VStack(spacing: 0) {
            gameHeader.padding(12)
            Divider().padding(.horizontal, 12)
            setupRow
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
        }
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.primary.opacity(0.08))
                .allowsHitTesting(false)
        }
    }

    private var gameHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            Group {
                if let artwork {
                    Image(nsImage: artwork).resizable().scaledToFit()
                } else {
                    Image(systemName: "gamecontroller")
                        .font(.system(size: 19, weight: .regular))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.primary.opacity(0.05))
                }
            }
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.primary.opacity(0.07)))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text("Yakuza 6 – The Song of Life")
                    .font(.system(size: 16, weight: .semibold))
                    .lineLimit(1)
                    .foregroundStyle(.primary)
                if let game = model.game {
                    Text(locationLabel(game))
                        .lineLimit(1).truncationMode(.middle)
                        .help(game.path)
                        .accessibilityLabel("Game location: \(game.path)")
                } else {
                    Text("No game location selected")
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)

            Menu {
                Button("Find Game Automatically") { model.refresh(preferDetected: true) }
                    .help("Search \(model.platform.title) and connected Steam libraries.")
                Button("Choose Game Manually…", action: model.chooseGame)
            } label: {
                Text("Game Files…")
            }
            .menuStyle(.borderedButton)
            .fixedSize()
            .accessibilityLabel("Game Files")
            .help("Find Yakuza 6 or choose its folder manually")
            .disabled(model.busy)
        }
        .foregroundStyle(.primary)
    }

    private var setupRow: some View {
        let selection = Binding(get: { model.prefixID }, set: { id in
            if let prefix = model.prefixes.first(where: { $0.id == id }) { model.select(prefix) }
        })
        let setup = model.platform.setupName
        return HStack(spacing: 12) {
            Text(setup)
                .foregroundStyle(.secondary)
                .frame(width: 56, alignment: .leading)
                .accessibilityHidden(true)
            Picker(setup, selection: selection) {
                if model.prefixID.isEmpty { Text("Select a \(setup.lowercased())").tag("") }
                ForEach(model.prefixes) { prefix in Text(prefix.name).tag(prefix.id) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(maxWidth: 240, alignment: .leading)
            .disabled(model.busy || model.prefixes.isEmpty)
            Spacer(minLength: 0)
            Button("Choose…") {
                switch model.platform {
                case .crossOver: model.chooseBottle()
                case .sikarugir: model.chooseWrapper()
                }
            }
            .accessibilityLabel("Choose \(model.platform.title) \(setup)")
            .disabled(model.busy)
        }
        .font(.system(size: 13))
    }

    private var status: FixStatus {
        if let activity = model.activity { return FixStatus(activity.title, kind: .busy) }
        if let error = model.error {
            return FixStatus(model.failedActivity?.failureTitle ?? "Couldn’t complete the selection", detail: error, kind: .error)
        }
        if model.installed {
            let detail = model.steamAvailable ? model.notice : "Steam is missing from this \(model.platform.setupName.lowercased())."
            return FixStatus("Fix applied", detail: detail, kind: .success)
        }
        if model.prefix == nil {
            let setup = model.platform.setupName.lowercased()
            return FixStatus("No \(setup) selected", detail: "Choose the \(setup) where Steam is installed.", kind: .attention)
        }
        if model.platform == .crossOver && model.crossOver == nil {
            return FixStatus("CrossOver not found", detail: "Choose a CrossOver app in Options.", kind: .attention)
        }
        if model.game == nil { return FixStatus("Game not found", detail: "Choose the game folder to continue.", kind: .attention) }
        return FixStatus("Fix not applied", detail: model.notice ?? (model.otherDLL ? "The existing input DLL will be backed up." : nil), kind: .idle)
    }

    private var statusPanel: some View {
        let status = status
        let tint: Color = switch status.kind {
        case .success: green
        case .error: Color(nsColor: .systemRed)
        default: .secondary
        }
        return HStack(spacing: 10) {
            Group {
                if status.kind == .busy {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: status.kind.symbol)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(tint)
                }
            }
            .frame(width: 19)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(status.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                if let detail = status.detail {
                    Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.tail).help(detail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if status.kind == .error {
                Button("Details…") { showErrorDetails = true }
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background {
            RoundedRectangle(cornerRadius: 9)
                .fill(status.kind == .success ? green.opacity(0.10) :
                      status.kind == .error ? tint.opacity(0.065) : Color.primary.opacity(0.035))
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: status.kind)
        }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            if model.platform == .crossOver {
                Menu {
                    if let crossOver = model.crossOver { Text(crossOver.deletingPathExtension().lastPathComponent) }
                    Button("Choose CrossOver App…", action: model.chooseCrossOver)
                } label: {
                    Text("Options")
                }
                .menuStyle(.borderedButton)
                .fixedSize()
                .disabled(model.busy)
            }
            Button("Undo Fix") { model.perform(.removing) }
                .help("Restore the original game files and settings")
                .disabled(!model.ready || !model.installed)
            Spacer()
            Button {
                model.perform(model.installed ? .launching : .applying)
            } label: {
                Group {
                    if model.installed {
                        Label("Play", systemImage: "play.fill")
                            .labelStyle(.titleAndIcon)
                    } else {
                        Text("Apply Fix")
                    }
                }
                .frame(minWidth: 77)
            }
            .buttonStyle(.borderedProminent)
            .tint(model.installed ? green : .accentColor)
            .keyboardShortcut(.defaultAction)
            .disabled(!model.ready || (model.installed && !model.steamAvailable))
        }
        .controlSize(.large)
    }

    private func locationLabel(_ game: URL) -> String {
        var path = game.deletingLastPathComponent().path
        if path.hasSuffix("/steamapps/common") { path.removeLast("/steamapps/common".count) }
        if path.hasPrefix("/Volumes/") { return String(path.dropFirst("/Volumes/".count)) }
        return (path as NSString).abbreviatingWithTildeInPath
    }
}

private struct FixStatus {
    enum Kind: Equatable {
        case idle, attention, busy, success, error

        var symbol: String {
            switch self {
            case .idle, .busy: return "circle"
            case .attention: return "info.circle"
            case .success: return "checkmark.circle.fill"
            case .error: return "exclamationmark.circle.fill"
            }
        }
    }

    let title: String
    let detail: String?
    let kind: Kind

    init(_ title: String, detail: String? = nil, kind: Kind) {
        self.title = title
        self.detail = detail
        self.kind = kind
    }
}
