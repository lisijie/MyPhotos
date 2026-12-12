import AppKit
import SwiftUI

/// Toolbar search field backed by NSSearchField. NSSearchField sends its action
/// for every edit when `sendsSearchStringImmediately` is enabled, which is more
/// reliable inside an NSToolbar than delegate callbacks. Cmd-F focuses it via
/// the focus token.
struct ToolbarSearchField: View {
    @Binding var text: String
    var focusToken: Int
    var onTextChange: (String) -> Void

    var body: some View {
        SearchFieldRepresentable(text: $text, focusToken: focusToken,
                                 onTextChange: onTextChange)
            .frame(width: 188, height: 24)
    }
}

private struct SearchFieldRepresentable: NSViewRepresentable {
    @Binding var text: String
    var focusToken: Int
    var onTextChange: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = "搜索照片"
        field.stringValue = text
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.searchFieldChanged(_:))
        field.sendsWholeSearchString = false
        field.sendsSearchStringImmediately = true
        field.maximumRecents = 0
        field.recentSearches = []
        field.controlSize = .small
        field.font = NSFont.systemFont(ofSize: 11.5)
        field.focusRingType = .none
        context.coordinator.startPolling(field: field)
        return field
    }

    static func dismantleNSView(_ nsView: NSSearchField, coordinator: Coordinator) {
        coordinator.stopPolling()
    }

    func updateNSView(_ nsView: NSSearchField, context: Context) {
        context.coordinator.parent = self
        if nsView.stringValue != text {
            nsView.stringValue = text
            context.coordinator.lastValue = text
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
        var lastValue = ""
        private var timer: Timer?

        init(parent: SearchFieldRepresentable) {
            self.parent = parent
        }

        func startPolling(field: NSSearchField) {
            stopPolling()
            lastValue = field.stringValue
            // NSSearchField's field editor inside an NSToolbar does not deliver
            // delegate change callbacks reliably; poll the lightweight value
            // while the field exists so search is still live.
            let timer = Timer(timeInterval: 0.12, repeats: true) { [weak self, weak field] _ in
                guard let self, let field else { return }
                let current = field.currentEditor()?.string ?? field.stringValue
                guard current != self.lastValue else { return }
                self.lastValue = current
                self.parent.onTextChange(current)
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }

        func stopPolling() {
            timer?.invalidate()
            timer = nil
        }

        deinit {
            stopPolling()
        }

        @objc func searchFieldChanged(_ sender: NSSearchField) {
            parent.onTextChange(sender.stringValue)
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField else { return }
            parent.onTextChange(field.stringValue)
        }
    }
}
