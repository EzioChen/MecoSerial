import SwiftUI

struct BaudRateComboBox: View {
    @Binding var baudRate: Int
    var onCommit: (Int) -> Void

    @State private var text: String
    @FocusState private var isFocused: Bool

    init(baudRate: Binding<Int>, onCommit: @escaping (Int) -> Void) {
        _baudRate = baudRate
        self.onCommit = onCommit
        _text = State(initialValue: "\(baudRate.wrappedValue)")
    }

    var body: some View {
        HStack(spacing: 0) {
            TextField("Baud", text: $text)
                .textFieldStyle(.plain)
                .focused($isFocused)
                .frame(width: 96)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .onSubmit(commit)
                .onChange(of: baudRate) { newValue in
                    text = "\(newValue)"
                }
                .onChange(of: isFocused) { focused in
                    if !focused {
                        commit()
                    }
                }

            Menu {
                ForEach(BaudRate.presets, id: \.self) { preset in
                    Button {
                        apply(preset)
                    } label: {
                        HStack {
                            Text(BaudRate.formatted(preset))
                            if preset == baudRate {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            // Borderless menus report a flexible min width and can collapse to 0
            // when a parent HStack is under horizontal pressure.
            .fixedSize()
            .frame(width: 22, height: 22)
            .help("Baud rate presets")
            .accessibilityLabel("Baud rate presets")
        }
        .fixedSize(horizontal: true, vertical: false)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
        )
        .onExitCommand {
            text = "\(baudRate)"
            isFocused = false
        }
    }

    private func commit() {
        guard let parsed = BaudRate.parse(text) else {
            text = "\(baudRate)"
            return
        }
        apply(parsed)
    }

    private func apply(_ value: Int) {
        let clamped = BaudRate.clamp(value)
        baudRate = clamped
        text = "\(clamped)"
        onCommit(clamped)
    }
}
