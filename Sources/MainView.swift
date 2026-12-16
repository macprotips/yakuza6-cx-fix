import AppKit
import SwiftUI

struct MainView: View {
    @StateObject var model = FixModel()
    @State private var artwork: NSImage?
    @State private var showErrorDetails = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let green = Color(nsColor: .systemGreen)

    var body: some View {
        VStack(spacing: 0) {
            gameHeader
            Divider().padding(.vertical, 14)
            bottleRow
            statusPanel.padding(.top, 12)
            actions.padding(.top, 17)
        }
        .padding(22)
        .frame(width: 540)
        .background(Color(nsColor: .windowBackgroundColor))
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

    private var gameHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            Group {
                if let artwork {
                    Image(nsImage: artwork).resizable().scaledToFit()
                } else {
                    Image(systemName: "gamecontroller")
                        .font(.system(size: 22, weight: .regular))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.primary.opacity(0.05))
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Color.primary.opacity(0.07)))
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
                    .help("Search CrossOver bottles and connected Steam libraries for Yakuza 6.")
                Button("Choose Game Manually…", action: model.chooseGame)
            } label: {
                Text("Choose…")
            }
            .menuStyle(.borderedButton)
            .controlSize(.large)
            .fixedSize()
            .accessibilityLabel("Choose Game")
            .help("Find Yakuza 6 or choose its folder manually")
            .disabled(model.busy)
        }
        .foregroundStyle(.primary)
    }

    private var bottleRow: some View {
        let selection = Binding(get: { model.bottleID }, set: { id in
            model.bottleID = id
            model.clearFeedback()
            model.updateSelection()
        })
        return HStack(spacing: 12) {
            Text("CrossOver Bottle")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Picker("CrossOver Bottle", selection: selection) {
                if model.bottleID.isEmpty { Text("Select a bottle").tag("") }
                ForEach(model.bottles) { bottle in Text(bottle.name).tag(bottle.id) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .controlSize(.large)
            .frame(width: 265, alignment: .leading)
            .help("Select the CrossOver bottle that contains Steam")
            .disabled(model.busy)
            Spacer(minLength: 0)
        }
        .font(.system(size: 13))
        .padding(.horizontal, 13)
        .frame(height: 45)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
    }

    private var status: FixStatus {
        if let activity = model.activity { return FixStatus(activity.title, kind: .busy) }
        if let error = model.error {
            return FixStatus(model.failedActivity?.failureTitle ?? "Couldn’t complete the selection", detail: error, kind: .error)
        }
        if model.installed {
            let detail = model.steamAvailable ? model.notice : "Steam is missing from this bottle."
            return FixStatus("Fix applied", detail: detail, kind: .success)
        }
        if model.game == nil { return FixStatus("Game not found", detail: "Choose the game folder to continue.", kind: .attention) }
        if model.crossOver == nil { return FixStatus("CrossOver not found", detail: "Choose a CrossOver app in Options.", kind: .attention) }
        if model.bottle == nil { return FixStatus("No bottle selected", detail: "Select the bottle where Steam is installed.", kind: .attention) }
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
        .padding(.horizontal, 13)
        .frame(height: 44)
        .background {
            RoundedRectangle(cornerRadius: 9)
                .fill(status.kind == .success ? green.opacity(0.10) :
                      status.kind == .error ? tint.opacity(0.065) : Color.primary.opacity(0.035))
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: status.kind)
        }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            Menu {
                if let crossOver = model.crossOver { Text(crossOver.deletingPathExtension().lastPathComponent) }
                Button("Choose CrossOver App…", action: model.chooseCrossOver)
                Button("Choose Bottle Folder…", action: model.chooseBottle)
            } label: { Text("Options") }
                .menuStyle(.borderedButton)
                .fixedSize()
                .disabled(model.busy)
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
