import AppKit
import SwiftUI

/// Toolbar search field backed by NSSearchField. SwiftUI's FocusState is not
/// reliable inside an NSToolbar, so Cmd-F focuses the native field directly.
struct ToolbarSearchField: View {
    @Binding var text: String
    var focusToken: Int
    var onSubmit: () -> Void
    var onClear: () -> Void

    var body: some View {
        SearchFieldRepresentable(text: $text, focusToken: focusToken,
                                 onSubmit: onSubmit, onClear: onClear)
            .frame(width: 188, height: 24)
    }
}

private struct SearchFieldRepresentable: NSViewRepresentable {
    @Binding var text: String
    var focusToken: Int
    var onSubmit: () -> Void
    var onClear: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = "搜索照片"
        field.stringValue = text
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.submit(_:))
        field.sendsWholeSearchString = false
        field.sendsSearchStringImmediately = true
        field.controlSize = .small
        field.font = NSFont.systemFont(ofSize: 11.5)
        field.focusRingType = .none
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ nsView: NSSearchField, context: Context) {
        context.coordinator.parent = self
        if nsView.stringValue != text {
            nsView.stringValue = text
        }
        if context.coordinator.lastFocusToken != focusToken {
            context.coordinator.lastFocusToken = focusToken
            DispatchQueue.main.async {
                guard let window = nsView.window else { return }
                window.makeFirstResponder(nsView)
                nsView.currentEditor()?.selectAll(nil)
            }
        }
    }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: SearchFieldRepresentable
        var lastFocusToken = 0

        init(parent: SearchFieldRepresentable) {
            self.parent = parent
        }

        @objc func submit(_ sender: NSSearchField) {
            parent.onSubmit()
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField else { return }
            parent.text = field.stringValue
            if field.stringValue.isEmpty {
                parent.onClear()
            }
        }
    }
}
