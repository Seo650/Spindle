import AppKit
import ServiceManagement
import SpindleCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var preferences: Preferences
    @StateObject private var model = SettingsModel()

    private static let projectURL = URL(string: "https://github.com/Seo650/Spindle")!

    var body: some View {
        Form {
            general
            saving
            favorites
            vaults
            about
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .onAppear {
            preferences.refreshVaults()
            preferences.refreshLoginItem()
        }
        .sheet(item: $model.pickerTarget) { target in
            FolderPicker(vaults: preferences.vaults) { folder in
                pick(folder, for: target)
                model.pickerTarget = nil
            } onCancel: {
                model.pickerTarget = nil
            }
        }
    }

    // MARK: General

    private var general: some View {
        Section {
            Toggle(isOn: Binding(
                get: { preferences.opensAtLogin },
                set: { preferences.setOpensAtLogin($0) }
            )) {
                Text(verbatim: L("settings.openAtLogin"))
            }

            if preferences.loginNeedsApproval {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: L("settings.loginNeedsApproval"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button {
                        SMAppService.openSystemSettingsLoginItems()
                    } label: {
                        Text(verbatim: L("settings.openLoginItems"))
                    }
                }
            }

            HStack(spacing: 8) {
                Text(verbatim: L("settings.shortcut"))
                Spacer(minLength: 8)
                ShortcutRecorder(preferences: preferences, taken: $model.shortcutTaken)
                    .frame(width: 128, height: 22)
                if preferences.hotkey != .standard {
                    Button {
                        model.shortcutTaken = !preferences.changeHotkey(to: .standard)
                    } label: {
                        Text(verbatim: L("settings.reset"))
                    }
                }
            }

            if preferences.hotkeyTaken || model.shortcutTaken {
                Label {
                    Text(verbatim: L("settings.shortcut.taken"))
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .font(.callout)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
            }
        } header: {
            Text(verbatim: L("settings.section.general"))
        }
    }

    // MARK: Saving

    private var saving: some View {
        Section {
            HStack(spacing: 8) {
                Text(verbatim: L("settings.defaultFolder"))
                Spacer(minLength: 8)
                Text(verbatim: preferences.folders.defaultFolder?.displayPath ?? L("settings.notChosen"))
                    .foregroundStyle(preferences.folders.defaultFolder == nil ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(preferences.folders.defaultFolder?.url.path ?? "")
                Button {
                    model.pickerTarget = .defaultFolder
                } label: {
                    Text(verbatim: L("settings.choose"))
                }
            }

            Toggle(isOn: $preferences.addDate) {
                Text(verbatim: L("settings.addDate"))
            }
            Text(verbatim: L("settings.addDate.explanation"))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } header: {
            Text(verbatim: L("settings.section.saving"))
        }
    }

    // MARK: Favourites

    private var favorites: some View {
        let favorites = preferences.folders.favorites
        return Section {
            if favorites.isEmpty {
                Text(verbatim: L("settings.favorites.empty"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(favorites.enumerated()), id: \.element) { pair in
                let index = pair.offset
                let folder = pair.element
                HStack(spacing: 8) {
                    Text(verbatim: "⌘\(index + 1)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 30, alignment: .leading)
                    Text(verbatim: folder.displayPath)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(folder.url.path)
                    Spacer(minLength: 8)
                    Button {
                        preferences.folders.moveFavorite(from: index, to: index - 1)
                    } label: {
                        Image(systemName: "arrow.up")
                    }
                    .buttonStyle(.borderless)
                    .disabled(index == 0)
                    .help(L("settings.favorite.up"))
                    .accessibilityLabel(Text(verbatim: L("settings.favorite.up")))
                    Button {
                        preferences.folders.moveFavorite(from: index, to: index + 1)
                    } label: {
                        Image(systemName: "arrow.down")
                    }
                    .buttonStyle(.borderless)
                    .disabled(index == favorites.count - 1)
                    .help(L("settings.favorite.down"))
                    .accessibilityLabel(Text(verbatim: L("settings.favorite.down")))
                    Button {
                        preferences.folders.toggleFavorite(folder)
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .help(L("settings.favorite.remove"))
                    .accessibilityLabel(Text(verbatim: L("settings.favorite.remove")))
                }
            }
            Button {
                model.pickerTarget = .favorite
            } label: {
                Text(verbatim: L("settings.addFolder"))
            }
            .disabled(favorites.count >= FolderChoice.maxFavorites)
        } header: {
            Text(verbatim: L("settings.section.favorites"))
        }
    }

    // MARK: Vaults

    private var vaults: some View {
        Section {
            if preferences.vaults.isEmpty {
                Text(verbatim: L("settings.vaults.empty"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ForEach(preferences.vaults, id: \.path) { vault in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: vault.name)
                        Text(verbatim: Self.abbreviatingHome(vault.path))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(vault.path)
                    }
                    Spacer(minLength: 8)
                    if preferences.isManual(vault) {
                        Button {
                            preferences.removeManualVault(vault)
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .help(L("settings.vault.remove"))
                        .accessibilityLabel(Text(verbatim: L("settings.vault.remove")))
                    }
                }
            }
            Button {
                chooseVault()
            } label: {
                Text(verbatim: L("settings.addVault"))
            }
        } header: {
            Text(verbatim: L("settings.section.vaults"))
        }
    }

    // MARK: About

    private var about: some View {
        Section {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: "Spindle")
                    .font(.headline)
                Text(verbatim: LF("settings.version", Self.appVersion))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Link(destination: Self.projectURL) {
                    Text(verbatim: L("settings.about.link"))
                }
            }
            Text(verbatim: L("settings.about.disclaimer"))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } header: {
            Text(verbatim: L("settings.section.about"))
        }
    }

    // MARK: Actions

    private func pick(_ folder: FolderRef, for target: PickerTarget) {
        switch target {
        case .defaultFolder:
            preferences.folders.setDefault(folder)
        case .favorite:
            guard !preferences.folders.isFavorite(folder),
                  preferences.folders.favorites.count < FolderChoice.maxFavorites else { return }
            preferences.folders.toggleFavorite(folder)
        }
    }

    private func chooseVault() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            preferences.addVault(url)
        }
    }

    private static func abbreviatingHome(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
        return path
    }

    private static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }
}

// The settings state lives in small observable models rather than @State:
// the command line toolchain this project is built with has no SwiftUI macro plugin.

private enum PickerTarget: String, Identifiable {
    case defaultFolder, favorite
    var id: String { rawValue }
}

@MainActor
private final class SettingsModel: ObservableObject {
    @Published var pickerTarget: PickerTarget?
    @Published var shortcutTaken = false
}

@MainActor
private final class FolderPickerModel: ObservableObject {
    @Published var folders: [FolderRef] = []
    @Published var loading = true
    @Published var selection: FolderRef?
    @Published var query = "" {
        didSet { if query != oldValue { selection = nil } }
    }
}

/// Sheet that lists every folder of every vault and lets the user search for one.
private struct FolderPicker: View {
    let vaults: [Vault]
    let onPick: (FolderRef) -> Void
    let onCancel: () -> Void

    @StateObject private var model = FolderPickerModel()
    @FocusState private var searchFocused: Bool

    private var results: [FolderRef] { FolderIndex.filter(model.folders, query: model.query) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: L("settings.picker.title"))
                .font(.headline)

            TextField(text: $model.query, prompt: Text(verbatim: L("settings.picker.search"))) {
                Text(verbatim: L("settings.picker.search"))
            }
            .textFieldStyle(.roundedBorder)
            .focused($searchFocused)
            .onSubmit { pickSelection() }

            if model.loading {
                VStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(verbatim: L("settings.picker.loading"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if results.isEmpty {
                Text(verbatim: model.folders.isEmpty ? L("settings.picker.noFolders") : L("settings.picker.noMatches"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(results, id: \.self, selection: $model.selection) { folder in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: folder.displayName)
                        Text(verbatim: folder.displayPath)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .simultaneousGesture(TapGesture(count: 2).onEnded {
                        model.selection = folder
                        onPick(folder)
                    })
                }
                .onKeyPress(.return) {
                    pickSelection()
                    return .handled
                }
                .onKeyPress(.escape) {
                    onCancel()
                    return .handled
                }
            }

            HStack {
                Spacer()
                Button(role: .cancel) {
                    onCancel()
                } label: {
                    Text(verbatim: L("settings.picker.cancel"))
                }
                .keyboardShortcut(.cancelAction)
                Button {
                    pickSelection()
                } label: {
                    Text(verbatim: L("settings.picker.choose"))
                }
                .disabled(results.isEmpty)
            }
        }
        .padding(16)
        .frame(width: 420, height: 460)
        .onExitCommand(perform: onCancel)
        .task(id: vaults) { await load() }
    }

    private func load() async {
        model.loading = true
        searchFocused = true
        let vaults = self.vaults
        let folders = await Task.detached(priority: .userInitiated) {
            vaults.flatMap { FolderIndex.folders(in: $0) }
        }.value
        guard !Task.isCancelled else { return }
        model.folders = folders
        model.loading = false
    }

    private func pickSelection() {
        guard !model.loading, let folder = model.selection ?? results.first else { return }
        onPick(folder)
    }
}
