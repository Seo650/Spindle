import SpindleCore
import SwiftUI

struct CaptureView: View {
    @ObservedObject var model: CaptureModel
    @ObservedObject var preferences: Preferences

    var body: some View {
        VStack(spacing: 0) {
            header.padding(.horizontal, 12).padding(.vertical, 9)
            Divider()
            ZStack {
                MarkdownEditor(
                    handle: model.editor, initialText: model.draft, placeholder: L("editor.placeholder"),
                    onChange: model.textChanged, onCancel: { model.close() }
                )
                .opacity(model.isPickingFolder ? 0 : 1)
                .accessibilityHidden(model.isPickingFolder)
                if model.isPickingFolder { FolderPicker(model: model, preferences: preferences) }
            }
            .frame(maxHeight: .infinity)
            if let message = model.message { banner(message) }
            Divider()
            footer.padding(.horizontal, 12).padding(.vertical, 9)
        }
        .disabled(model.isSaving)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Picker("", selection: $model.mode) {
                Text(verbatim: L("mode.new")).tag(CaptureModel.Mode.new)
                Text(verbatim: L("mode.append")).tag(CaptureModel.Mode.append)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            .disabled(model.recentNotes.isEmpty)
            .help(model.recentNotes.isEmpty ? L("error.noRecent") : "")
            if model.mode == .append { recentMenu }
            Spacer(minLength: 0)
            if model.hasObsidian {
                Button { model.openObsidian() } label: { ObsidianMark().modifier(HeaderIcon()) }
                    .buttonStyle(.plain)
                    .help(L("obsidian.open"))
                    .accessibilityLabel(Text(verbatim: L("obsidian.open")))
            }
            Button { model.openSettings() } label: { Image(systemName: "gearshape").modifier(HeaderIcon()) }
                .buttonStyle(.plain)
                .help(L("menu.settings") + " (⌘,)")
                .accessibilityLabel(Text(verbatim: L("menu.settings")))
        }
    }

    private var recentMenu: some View {
        Menu {
            ForEach(model.recentNotes, id: \.path) { note in
                Button { model.appendTarget = note } label: { Text(verbatim: note.title) }
            }
        } label: {
            Text(verbatim: (model.appendTarget ?? model.recentNotes.first)?.title ?? "").lineLimit(1).truncationMode(.tail)
        }
        .menuStyle(.borderlessButton)
        .accessibilityLabel(Text(verbatim: L("append.choose")))
    }

    private func banner(_ text: String) -> some View {
        Label { Text(verbatim: text).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "exclamationmark.triangle.fill") }
            .font(.callout).foregroundStyle(.red)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.vertical, 7)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.mode == .new, !preferences.folders.favorites.isEmpty { favorites }
            HStack(spacing: 8) {
                if model.mode == .new { folderControls } else {
                    Text(verbatim: L("append.hint")).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if model.isSaving { ProgressView().controlSize(.small) }
                Button { model.save() } label: { Text(verbatim: L("action.save") + "  ⌘↩") }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isBlank || model.isPickingFolder)
            }
        }
    }

    private var favorites: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(preferences.folders.favorites.enumerated()), id: \.element) { index, folder in
                    let selected = preferences.folders.current == folder
                    Button { model.pickFavorite(index) } label: {
                        HStack(spacing: 5) {
                            Text(verbatim: folder.displayName).lineLimit(1)
                            Text(verbatim: "⌘\(index + 1)").font(.caption2).opacity(0.6)
                        }
                        .font(.callout)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .foregroundStyle(selected ? Color.accentColor : .primary)
                        .background(Capsule().fill(selected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.07)))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(folder.displayPath)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }

    @ViewBuilder private var folderControls: some View {
        let folders = preferences.folders
        Button { model.isPickingFolder ? model.stopPicking() : model.startPicking() } label: {
            Label { Text(verbatim: folders.current?.displayName ?? L("folder.choose")).lineLimit(1).truncationMode(.middle) }
                icon: { Image(systemName: "folder") }
        }
        .help((folders.current?.displayPath ?? L("folder.choose")) + " (⌘O)")
        if let current = folders.current {
            let favorite = folders.isFavorite(current)
            Button { preferences.folders.toggleFavorite(current) } label: { Image(systemName: favorite ? "star.fill" : "star") }
                .buttonStyle(.borderless)
                .disabled(!favorite && folders.favorites.count >= FolderChoice.maxFavorites)
                .help(L(favorite ? "favorite.remove" : "favorite.add"))
                .accessibilityLabel(Text(verbatim: L(favorite ? "favorite.remove" : "favorite.add")))
            if current != folders.defaultFolder {
                Button { preferences.folders.makeCurrentDefault() } label: { Text(verbatim: L("folder.makeDefault")).lineLimit(1) }
                    .buttonStyle(.link)
                    .fixedSize()
            }
        }
    }
}

/// Same tone and click area for the icons at the top right.
private struct HeaderIcon: ViewModifier {
    func body(content: Content) -> some View {
        content.foregroundStyle(.secondary).frame(width: 24, height: 22).contentShape(Rectangle())
    }
}

/// Obsidian's own logo in one colour, shape unchanged.
private struct ObsidianMark: View {
    private static let image: NSImage? = {
        let image = Bundle.main.url(forResource: "obsidian-mark", withExtension: "svg").flatMap(NSImage.init(contentsOf:))
        image?.isTemplate = true
        return image
    }()

    var body: some View {
        if let image = Self.image {
            Image(nsImage: image).renderingMode(.template).resizable().scaledToFit().frame(height: 14)
        } else {
            Image(systemName: "arrow.up.forward.app")
        }
    }
}

private struct FolderPicker: View {
    @ObservedObject var model: CaptureModel
    @ObservedObject var preferences: Preferences

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                SearchField(text: $model.query, placeholder: L("folder.search"),
                            onMove: model.moveHighlight, onSubmit: model.chooseHighlighted, onCancel: cancel)
                if model.isLoadingFolders { ProgressView().controlSize(.mini) }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            if preferences.folders.defaultFolder == nil {
                Text(verbatim: L("folder.firstRun")).font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.bottom, 8)
            }
            if model.matches.isEmpty, model.creatable == nil, !model.isLoadingFolders { empty } else { list }
        }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(model.matches, id: \.self) { folder in
                        row(folder).id(folder)
                    }
                    if let folder = model.creatable { createRow(folder).id(folder) }
                }
                .padding(.horizontal, 8).padding(.bottom, 8)
            }
            .onChange(of: model.highlighted) { _, folder in if let folder { proxy.scrollTo(folder) } }
        }
    }

    private func row(_ folder: FolderRef) -> some View {
        let on = folder == model.highlighted
        return Button { model.choose(folder) } label: {
            HStack(spacing: 7) {
                Image(systemName: folder.relativePath.isEmpty ? "shippingbox" : "folder").foregroundStyle(on ? .white : .secondary)
                Text(verbatim: folder.displayName).lineLimit(1).layoutPriority(1)
                Text(verbatim: folder.displayPath).font(.caption).foregroundStyle(on ? .white.opacity(0.8) : .secondary)
                    .lineLimit(1).truncationMode(.head)
                Spacer(minLength: 0)
            }
            .foregroundStyle(on ? .white : .primary)
            .padding(.horizontal, 7).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6).fill(on ? Color.accentColor : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func createRow(_ folder: FolderRef) -> some View {
        let on = folder == model.highlighted
        return Button { model.create(folder) } label: {
            HStack(spacing: 7) {
                Image(systemName: "folder.badge.plus").foregroundStyle(on ? .white : .secondary)
                Text(verbatim: LF("folder.create", folder.displayPath)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .foregroundStyle(on ? .white : .primary)
            .padding(.horizontal, 7).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6).fill(on ? Color.accentColor : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var empty: some View {
        VStack(spacing: 10) {
            Text(verbatim: L(preferences.vaults.isEmpty ? "folder.noVault" : "folder.noMatch"))
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
            if preferences.vaults.isEmpty {
                Button { model.openSettings() } label: { Text(verbatim: L("folder.addVault")) }
            }
        }
        .padding().frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func cancel() {
        // Nothing to go back to before the first folder is chosen.
        if preferences.folders.current == nil { model.close() } else { model.stopPicking() }
    }
}
