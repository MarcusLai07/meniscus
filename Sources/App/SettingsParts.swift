// What the pages of Settings are made of (docs/THEMES.md): a page, its groups, and the lines, switches and choices in them.
// Every page asks these parts and none of macOS's form, so that a kit can draw them its own way.

import BarModel
import SwiftUI

/// Everything below a page's tabs, as high as it needs: it scrolls.
struct SettingsPageBody<Groups: View>: View {
    var theme: Theme
    @ViewBuilder var groups: Groups

    var body: some View {
        switch theme.kit {
        case .standard, .liquid: Form { groups }.formStyle(.grouped)
        }
    }
}

/// Lines that belong together, under their title and over a note.
struct SettingsGroup<Lines: View, Trailing: View>: View {
    var title: String?
    var note: String?
    var theme: Theme
    var lines: Lines
    /// At the end of the title's line.
    var trailing: Trailing

    init(title: String? = nil, note: String? = nil, theme: Theme, @ViewBuilder lines: () -> Lines, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        (self.title, self.note, self.theme, self.lines, self.trailing) = (title, note, theme, lines(), trailing())
    }

    var body: some View {
        switch theme.kit {
        case .standard, .liquid:
            Section { lines } header: {
                if let title {
                    HStack {
                        Text(title)
                        Spacer()
                        trailing
                    }
                }
            } footer: {
                if let note { Text(note).footnote() }
            }
        }
    }
}

/// A label, and at the end of its line what goes with it.
struct SettingsLine<Control: View>: View {
    var label: String
    var theme: Theme
    @ViewBuilder var control: Control

    var body: some View {
        switch theme.kit {
        case .standard, .liquid: LabeledContent(label) { control }
        }
    }
}

struct SettingsSwitch: View {
    var label: String
    @Binding var isOn: Bool
    /// Of what it switches, shown before the label.
    var tint: RGBA?
    /// On its own in a title's line. The label is for VoiceOver then.
    var small = false
    var theme: Theme

    var body: some View {
        switch theme.kit {
        case .standard, .liquid:
            if small {
                Toggle(label, isOn: $isOn).labelsHidden().controlSize(.mini)
            } else if let tint {
                Toggle(isOn: $isOn) {
                    HStack(spacing: 8) {
                        Circle().fill(Color(tint)).frame(width: 9, height: 9)
                        Text(label).lineLimit(1)
                    }
                }
            } else {
                Toggle(label, isOn: $isOn)
            }
        }
    }
}

/// From nothing to all, with the percentage beside it.
struct SettingsSlider: View {
    var label: String
    @Binding var value: Double
    var theme: Theme

    var body: some View {
        switch theme.kit {
        case .standard, .liquid:
            LabeledContent(label) {
                HStack {
                    Slider(value: $value, in: 0 ... 1).labelsHidden().frame(width: 190).accessibilityLabel(label)
                    Text(value.formatted(.percent.precision(.fractionLength(0))))
                        .monospacedDigit().foregroundStyle(.secondary).frame(width: 42, alignment: .trailing)
                }
            }
        }
    }
}

struct SettingsChoice<Value: Hashable>: View {
    enum Kind {
        /// Side by side across the whole line. The label is for VoiceOver.
        case tabs
        /// Side by side, after the label.
        case few
        case menu
    }

    var label: String
    @Binding var selection: Value
    var options: [(Value, String)]
    var kind = Kind.menu
    var theme: Theme

    var body: some View {
        switch theme.kit {
        case .standard, .liquid:
            let picker = Picker(label, selection: $selection) { ForEach(options, id: \.0) { Text($0.1).tag($0.0) } }
            switch kind {
            case .tabs: picker.pickerStyle(.segmented).labelsHidden()
            case .few: picker.pickerStyle(.segmented)
            case .menu: picker
            }
        }
    }
}

struct SettingsButton: View {
    var title: String
    /// What the page is there for just now.
    var strong = false
    var theme: Theme
    var action: () -> Void

    var body: some View {
        switch theme.kit {
        case .standard, .liquid:
            if strong { Button(title, action: action).buttonStyle(.borderedProminent) } else { Button(title, action: action) }
        }
    }
}

/// What is in the way, or went wrong.
struct SettingsAlert: View {
    var text: String
    var symbol = "exclamationmark.triangle"
    var theme: Theme

    var body: some View {
        switch theme.kit {
        case .standard, .liquid: Label(text, systemImage: symbol).fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension View {
    /// The notes under a group, which a form would set to the right.
    func footnote() -> some View {
        font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }
}
