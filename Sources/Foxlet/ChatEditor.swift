import AppKit
import SwiftUI

/// A plain-text editor with a separate undo stack for each mounted conversation.
/// Return during input-method composition must never submit a message.
final class ChatTextView:NSTextView {
    var sendMessage:(()->Void)?
    var resize:((CGFloat)->Void)?
    var lastFocus:UUID?
    var pendingFocus = false
    private let edits = UndoManager()
    override var undoManager:UndoManager? { edits }
    override func keyDown(with event:NSEvent) {
        let flags = event.modifierFlags.intersection([.command,.shift,.option,.control])
        if (event.keyCode == 36 || event.keyCode == 76) && !hasMarkedText() {
            if flags.isEmpty || flags == .command {
                if !event.isARepeat { sendMessage?() }
                return
            }
            if flags == .shift || flags == .option {
                insertText("\n",replacementRange:selectedRange())
                return
            }
        }
        super.keyDown(with:event)
    }
    override func didChangeText() {
        super.didChangeText()
        measure()
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { requestFocus(); measure() }
    }
    func requestFocus() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.pendingFocus,let window = self.window,window.isKeyWindow else { return }
            self.pendingFocus = false
            window.makeFirstResponder(self)
            self.scrollRangeToVisible(self.selectedRange())
        }
    }
    func measure() {
        guard let layout = layoutManager,let container = textContainer,container.containerSize.width > 20 else { return }
        layout.ensureLayout(for:container)
        let used = max(layout.usedRect(for:container).maxY,layout.extraLineFragmentRect.maxY)
        let size = min(94,max(22,ceil(used)+4))
        DispatchQueue.main.async { [weak self] in self?.resize?(size) }
    }
}

struct ChatEditor:NSViewRepresentable {
    @Binding var text:String
    @Binding var height:CGFloat
    let focus:UUID
    let active:Bool
    let label:String
    let accent:Color
    let submit:()->Void

    final class Coordinator:NSObject,NSTextViewDelegate {
        var parent:ChatEditor
        init(_ parent:ChatEditor) { self.parent = parent }
        func textDidChange(_ notification:Notification) {
            guard let view = notification.object as? ChatTextView else { return }
            if view.string != parent.text { parent.text = view.string }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context:Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false; scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.scrollerStyle = .overlay
        let view = ChatTextView(frame:NSRect(x:0,y:0,width:380,height:22))
        view.minSize = .init(width:0,height:22)
        view.maxSize = .init(width:CGFloat.greatestFiniteMagnitude,height:CGFloat.greatestFiniteMagnitude)
        view.isRichText = false; view.importsGraphics = false
        view.isVerticallyResizable = true; view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.textContainer?.containerSize = .init(width:380,height:CGFloat.greatestFiniteMagnitude)
        view.textContainer?.widthTracksTextView = true
        view.textContainer?.lineFragmentPadding = 0
        view.textContainerInset = .init(width:0,height:2)
        view.font = .systemFont(ofSize:13.5)
        view.textColor = .white; view.drawsBackground = false
        view.isEditable = true; view.isSelectable = true; view.allowsUndo = true
        view.isAutomaticTextReplacementEnabled = false; view.isAutomaticSpellingCorrectionEnabled = false
        view.isAutomaticQuoteSubstitutionEnabled = false; view.isAutomaticDashSubstitutionEnabled = false
        view.isContinuousSpellCheckingEnabled = false; view.isGrammarCheckingEnabled = false
        view.isAutomaticLinkDetectionEnabled = false
        view.delegate = context.coordinator
        scroll.documentView = view
        return scroll
    }
    func updateNSView(_ scroll:NSScrollView,context:Context) {
        guard let view = scroll.documentView as? ChatTextView else { return }
        context.coordinator.parent = self
        view.setAccessibilityLabel(label)
        view.insertionPointColor = NSColor(accent)
        view.sendMessage = submit
        view.resize = { value in if value != height { height = value } }
        if view.string != text && !view.hasMarkedText() {
            view.string = text
            view.undoManager?.removeAllActions()
            view.setSelectedRange(NSRange(location:(text as NSString).length,length:0))
            view.measure()
        }
        if !active { view.lastFocus = nil; view.pendingFocus = false }
        else if view.lastFocus != focus {
            view.lastFocus = focus; view.pendingFocus = true
            view.requestFocus()
        }
    }
    static func dismantleNSView(_ scroll:NSScrollView,coordinator:Coordinator) {
        guard let view = scroll.documentView as? ChatTextView else { return }
        view.pendingFocus = false; view.sendMessage = nil; view.resize = nil
        view.delegate = nil; view.undoManager?.removeAllActions()
    }
}
