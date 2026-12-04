import SurimonoCore
import SwiftUI

struct BodyTypefacePicker: View {
    let title: LocalizedStringKey
    @Binding var selection: Typeface?
    var inherited: Typeface? = nil
    var allowsInstalled = true
    @State private var showing = false
    @State private var search = ""
    @State private var families: [String] = []
    @FocusState private var focusesSearch: Bool

    private var effectiveInherited: Typeface? {
        guard let inherited else { return nil }
        return !allowsInstalled && inherited.installedFamily != nil ? .style : inherited
    }

    private var isMissing: Bool {
        (selection ?? effectiveInherited)?.installedFamily.map { !Typeface.isFamilyInstalled($0) } ?? false
    }

    var body: some View {
        LabeledContent(title) {
            Button {
                if allowsInstalled { families = Typeface.availableFamilies() }
                search = ""
                showing.toggle()
            } label: {
                HStack(spacing: 5) {
                    valueLabel
                        .lineLimit(1)
                    if isMissing {
                        Image(systemName: "exclamationmark.circle")
                            .foregroundStyle(.secondary)
                            .help("Typeface unavailable; using the style’s typeface.")
                            .accessibilityLabel(Text("Typeface unavailable; using the style’s typeface."))
                    }
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityLabel(Text(title))
            .accessibilityValue(valueLabel)
            .popover(isPresented: $showing, arrowEdge: .bottom) { choices }
        }
    }

    private var valueLabel: Text {
        guard let selection else { return Text("Use Default Typeface") }
        return label(selection)
    }

    private func label(_ value: Typeface) -> Text {
        switch value {
        case .style: Text("As the Style")
        case .latex: Text("LaTeX Typeface")
        case .installed(let family): Text(verbatim: family)
        }
    }

    private var matches: [String] {
        families.filter { search.isEmpty || $0.localizedStandardContains(search) }
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 8) {
            if allowsInstalled {
                TextField("Search Installed Typefaces", text: $search)
                    .focused($focusesSearch)
                    .onSubmit {
                        if !search.isEmpty, let family = matches.first {
                            selection = .installed(family)
                            showing = false
                        }
                    }
            }
            if isMissing {
                Label("Typeface unavailable; using the style’s typeface.", systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if inherited != nil { row(nil) }
            row(.style)
            row(.latex)
            if allowsInstalled {
                Divider()
                if matches.isEmpty {
                    Text("No matching typefaces")
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(matches, id: \.self) { row(.installed($0)) }
                        }
                    }
                    .frame(height: 210)
                }
            }
        }
        .frame(width: 270)
        .padding(12)
        .onAppear { focusesSearch = allowsInstalled }
    }

    private func row(_ value: Typeface?) -> some View {
        Button {
            selection = value
            showing = false
        } label: {
            HStack {
                if let value {
                    label(value)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Use Default Typeface")
                        if let effectiveInherited {
                            label(effectiveInherited).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
                Image(systemName: "checkmark")
                    .opacity(selection == value ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selection == value ? .isSelected : [])
    }
}

struct DocumentTypefacePicker: View {
    let model: DocumentViewModel

    var body: some View {
        if model.offersTypeface {
            BodyTypefacePicker(
                title: "Typeface",
                selection: model.controlBinding(get: \.typefaceChoice, set: { $0.setTypeface($1) }),
                inherited: model.inheritedTypeface,
                allowsInstalled: model.allowsInstalledBodyTypeface)
        }
    }
}
