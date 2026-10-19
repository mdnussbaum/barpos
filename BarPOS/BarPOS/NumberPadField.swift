import SwiftUI

/// Number entry that never opens the system keyboard. The iPad's number keyboard
/// crashes BarPOS on this iPadOS version, so tapping the field opens BarPOS's own keypad.
/// Edits go straight into the bound text, so any `.onChange` on that text still fires.
struct NumberPadField: View {
    let placeholder: String
    @Binding var text: String
    var allowsDecimal: Bool = true
    var isSecure: Bool = false

    @Environment(\.multilineTextAlignment) private var textAlignment
    @State private var showingPad = false

    init(_ placeholder: String, text: Binding<String>, allowsDecimal: Bool = true, isSecure: Bool = false) {
        self.placeholder = placeholder
        self._text = text
        self.allowsDecimal = allowsDecimal
        self.isSecure = isSecure
    }

    private var display: String {
        if text.isEmpty { return placeholder }
        return isSecure ? String(repeating: "•", count: text.count) : text
    }

    private var frameAlignment: Alignment {
        switch textAlignment {
        case .trailing: return .trailing
        case .center: return .center
        default: return .leading
        }
    }

    var body: some View {
        Button {
            showingPad = true
        } label: {
            Text(display)
                .foregroundStyle(text.isEmpty ? Color.secondary : Color.primary)
                .frame(maxWidth: .infinity, alignment: frameAlignment)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showingPad) {
            NumberPadSheet(text: $text, placeholder: placeholder,
                           allowsDecimal: allowsDecimal, isSecure: isSecure)
        }
    }
}

private struct NumberPadSheet: View {
    @Binding var text: String
    let placeholder: String
    let allowsDecimal: Bool
    let isSecure: Bool
    @Environment(\.dismiss) private var dismiss

    private var keys: [[String]] {
        [["1", "2", "3"],
         ["4", "5", "6"],
         ["7", "8", "9"],
         [allowsDecimal ? "." : "", "0", "⌫"]]
    }

    private var display: String {
        if text.isEmpty { return placeholder }
        return isSecure ? String(repeating: "•", count: text.count) : text
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Text(display)
                    .font(.system(size: 32, weight: .semibold, design: .monospaced))
                    .foregroundStyle(text.isEmpty ? Color.secondary : Color.primary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)

                VStack(spacing: 8) {
                    ForEach(keys, id: \.self) { row in
                        HStack(spacing: 8) {
                            ForEach(row, id: \.self) { key in
                                Button {
                                    tap(key)
                                } label: {
                                    Text(key)
                                        .font(.system(size: 24, weight: .medium))
                                        .frame(maxWidth: .infinity, minHeight: 54)
                                        .background(key.isEmpty ? Color.clear : Color(.tertiarySystemFill))
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                                .buttonStyle(.plain)
                                .disabled(key.isEmpty)
                            }
                        }
                    }
                }

                Button("Clear", role: .destructive) { text = "" }
                    .padding(.top, 4)

                Spacer(minLength: 0)
            }
            .padding()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .bold()
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func tap(_ key: String) {
        switch key {
        case "⌫":
            if !text.isEmpty { text.removeLast() }
        case ".":
            if !text.contains(".") { text += text.isEmpty ? "0." : "." }
        case "":
            break
        default:
            if text.count < 15 { text += key }
        }
    }
}
