import SwiftUI

/// Let the field editor handle text and input methods. Intercept just the four
/// navigation commands before AppKit treats the arrows as cursor movement.
struct QuickOpenField: NSViewRepresentable {
    enum Command {
        case up, down, submit, cancel

        init?(_ selector: Selector, composing: Bool) {
            guard !composing else { return nil }
            switch selector {
            case #selector(NSResponder.moveUp(_:)): self = .up
            case #selector(NSResponder.moveDown(_:)): self = .down
            case #selector(NSResponder.insertNewline(_:)): self = .submit
            case #selector(NSResponder.cancelOperation(_:)): self = .cancel
            default: return nil
            }
        }
    }

    let text: String
    let prompt: String
    let change: (String) -> Void
    let perform: (Command) -> Void

    func makeNSView(context: Context) -> NSTextField {
        let field = SearchField()
        field.delegate = context.coordinator
        field.controlSize = .large
        field.isBezeled = false
        field.isBordered = false
        field.drawsBackground = false
        field.font = .systemFont(ofSize: 16)
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        field.textColor = .labelColor
        field.isEditable = true
        field.setAccessibilitySubrole(.searchField)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.setAccessibilityLabel("Quick Open search")
        field.setAccessibilityHelp("Use Up and Down to choose a result, Return to open it and Escape to close.")
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.owner = self
        field.placeholderString = prompt
        if field.stringValue != text { field.stringValue = text }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    private final class SearchField: NSTextField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.makeFirstResponder(self)
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var owner: QuickOpenField
        init(_ owner: QuickOpenField) { self.owner = owner }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            owner.change(field.stringValue)
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            guard let action = Command(command, composing: textView.hasMarkedText()) else { return false }
            owner.perform(action)
            return true
        }
    }
}
