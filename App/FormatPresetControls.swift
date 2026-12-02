import AppKit
import SurimonoCore
import SwiftUI

struct FormatPresetControls: View {
    let format: DocumentFormat
    let preferences: AppPreferences
    var htmlPresetIDs: Set<String> = []
    @State private var deleting: FormatPreset?
    @State private var failure: String?

    private var selected: FormatPreset { preferences.selectedFormatPreset(for: format) }

    var body: some View {
        let list = preferences.presets(for: format)
        let selected = self.selected
        let modified = selected.values != preferences.formatPresetValues(for: format)
        LabeledContent("Preset") {
            HStack(spacing: 9) {
                Picker(
                    "Preset",
                    selection: Binding(
                        get: { selected.id },
                        set: { id in
                            if let preset = list.first(where: { $0.id == id }) { select(preset) }
                        })
                ) {
                    if list.contains(where: { !$0.isBuiltIn }) {
                        Section("Built-in Presets") {
                            ForEach(list.filter(\.isBuiltIn)) { preset in
                                item(preset, modified: modified && preset.id == selected.id)
                            }
                        }
                        Section("Your Presets") {
                            ForEach(list.filter { !$0.isBuiltIn }) { preset in
                                item(preset, modified: modified && preset.id == selected.id)
                            }
                        }
                    } else {
                        ForEach(list) { preset in item(preset, modified: modified && preset.id == selected.id) }
                    }
                }
                .labelsHidden()
                .accessibilityIdentifier("format.preset")
                Menu {
                    if modified {
                        Button("Use Saved") { select(selected) }
                        if !selected.isBuiltIn {
                            Button("Overwrite") { preferences.overwriteFormatPreset(selected.id, for: format) }
                        }
                        Button("Save Preset As…") { nameCopy(current: true) }
                    }
                    Button("Duplicate…") { nameCopy(current: false) }
                    if !selected.isBuiltIn {
                        Button("Rename…") { rename() }
                        Button("Delete…", role: .destructive) { deleting = selected }
                    }
                    Divider()
                    Button("Export…") { exportPreset(selected) }
                    Button("Import…") { importPreset() }
                } label: {
                    Label("Preset Actions", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel(Text("Preset Actions"))
                .accessibilityIdentifier("format.preset.actions")
                .help(Text("Preset Actions"))
            }
        }
        .settingSearchRow("Preset")
        .alert(
            Text("Delete “\(deleting?.name ?? "")”?"),
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { preset in
            Button("Delete", role: .destructive) { preferences.removeFormatPreset(preset.id, for: format) }
            Button("Cancel", role: .cancel) {}
        }
        .alert(
            Text("Preset"), isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })
        ) {
            Button("OK") {}
        } message: {
            Text(verbatim: failure ?? "")
        }
    }

    private func item(_ preset: FormatPreset, modified: Bool) -> some View {
        let label =
            modified
            ? String(localized: "\(preset.name) (modified)") : preset.name
        return Text(verbatim: label).tag(preset.id)
    }

    private func select(_ preset: FormatPreset) {
        if let id = preset.values.htmlCleanup, !htmlPresetIDs.contains(id) {
            failure = String(localized: "The HTML preset “\(id)” is unavailable.")
            return
        }
        preferences.applyFormatPreset(preset)
    }

    private func prompt(title: String, initial: String, except: String? = nil) -> String? {
        SettingSetDialogs.promptName(title: title, initial: initial, fieldLabel: String(localized: "Preset Name")) {
            preferences.canNameFormatPreset($0, for: format, except: except)
                ? nil : String(localized: "A preset with this name already exists.")
        }
    }

    private func nameCopy(current: Bool) {
        let source = selected
        let values = current ? preferences.formatPresetValues(for: format) : source.values
        Task { @MainActor in
            await Task.yield()
            let proposed = String(localized: "\(source.name) Copy")
            if let name = prompt(title: String(localized: "Save Preset As…"), initial: proposed) {
                preferences.saveFormatPreset(named: name, for: format, values: values)
            }
        }
    }

    private func rename() {
        let source = selected
        Task { @MainActor in
            await Task.yield()
            if let name = prompt(title: String(localized: "Rename…"), initial: source.name, except: source.id) {
                preferences.renameFormatPreset(source.id, for: format, to: name)
            }
        }
    }

    private func exportPreset(_ preset: FormatPreset) {
        let opened = DocumentWindows.shared.openModels.flatMap(\.protectedSourceURLs)
        SettingSetFiles.chooseExport(named: preset.name) { url in
            do {
                try SettingSetFiles.write(
                    FormatPreset.archive(preset), to: url,
                    protecting: opened + DocumentWindows.shared.openModels.flatMap(\.protectedSourceURLs))
            } catch { failure = error.localizedDescription }
        }
    }

    private func importPreset() {
        SettingSetFiles.chooseImport(multiple: false) { urls in
            guard let url = urls.first else { return }
            do {
                let incoming = try FormatPreset.read(SettingSetFiles.readData(from: url), for: format)
                if let id = incoming.values.htmlCleanup, !htmlPresetIDs.contains(id) {
                    failure = String(localized: "The HTML preset “\(id)” is unavailable.")
                    return
                }
                if let conflict = preferences.presets(for: format).first(where: { $0.name == incoming.name }) {
                    let alert = NSAlert()
                    alert.messageText = String(localized: "A preset with this name already exists.")
                    alert.informativeText = incoming.name
                    alert.addButton(withTitle: String(localized: "Save Preset As…"))
                    if !conflict.isBuiltIn { alert.addButton(withTitle: String(localized: "Replace")) }
                    alert.addButton(withTitle: String(localized: "Cancel"))
                    switch alert.runModal() {
                    case .alertFirstButtonReturn:
                        if let name = prompt(
                            title: String(localized: "Save Preset As…"),
                            initial: String(localized: "\(incoming.name) Copy"))
                        {
                            _ = preferences.importFormatPreset(incoming, named: name)
                        }
                    case .alertSecondButtonReturn where !conflict.isBuiltIn:
                        _ = preferences.importFormatPreset(incoming, named: incoming.name, replacing: conflict.id)
                    default: break
                    }
                } else {
                    _ = preferences.importFormatPreset(incoming, named: incoming.name)
                }
            } catch let mismatch as FormatPreset.WrongFormat {
                failure = String(localized: "Import this preset in the settings for \(mismatch.actual.displayName).")
            } catch { failure = error.localizedDescription }
        }
    }
}
