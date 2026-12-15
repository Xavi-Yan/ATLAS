import SwiftUI
import UIKit

extension View {
    /// Put this on the content of a vertical `ScrollView` inside the panel. Dragging up then raises
    /// the panel before the content scrolls; dragging down scrolls the content back to its top
    /// before lowering the panel.
    func movesPanelWhenScrolled() -> some View { modifier(PanelScrollLinkModifier()) }
}

private struct PanelScrollLinkModifier: ViewModifier {
    @Environment(SheetState.self) private var sheet

    func body(content: Content) -> some View {
        content.background { PanelScrollLink(sheet: sheet).accessibilityHidden(true) }
    }
}

/// SwiftUI can't hand one drag over between a panel and the scroll view inside it, so this
/// invisible view finds the scroll view around it and listens to its pan gesture.
private struct PanelScrollLink: UIViewRepresentable {
    let sheet: SheetState

    func makeCoordinator() -> Coordinator { Coordinator(sheet: sheet) }

    func makeUIView(context: Context) -> FinderView {
        let view = FinderView()
        view.isUserInteractionEnabled = false
        view.onAttach = { [weak coordinator = context.coordinator] in coordinator?.attach(to: $0) }
        return view
    }

    func updateUIView(_ view: FinderView, context: Context) {}

    static func dismantleUIView(_ view: FinderView, coordinator: Coordinator) { coordinator.attach(to: nil) }

    final class FinderView: UIView {
        var onAttach: ((UIScrollView?) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            var ancestor = superview
            while let view = ancestor, !(view is UIScrollView) { ancestor = view.superview }
            onAttach?(window == nil ? nil : ancestor as? UIScrollView)
        }
    }

    final class Coordinator: NSObject {
        private let sheet: SheetState
        private weak var scrollView: UIScrollView?
        private var lastTranslation: CGFloat = 0
        private var lastOffset: CGFloat = 0
        private var startOffset: CGFloat = 0
        /// Whether the latest movement went to the panel rather than the content.
        private var isMovingPanel = false
        private var isTracking = false

        init(sheet: SheetState) { self.sheet = sheet }

        func attach(to newScrollView: UIScrollView?) {
            guard newScrollView !== scrollView else { return }
            scrollView?.panGestureRecognizer.removeTarget(self, action: #selector(handlePan))
            // The page closed in the middle of a drag.
            if isTracking { isTracking = false; sheet.settle() }
            scrollView = newScrollView
            newScrollView?.panGestureRecognizer.addTarget(self, action: #selector(handlePan))
        }

        @objc private func handlePan(_ pan: UIPanGestureRecognizer) {
            guard let scrollView else { return }
            switch pan.state {
            case .began:
                isTracking = true
                isMovingPanel = false
                lastTranslation = 0
                // The content has already followed the finger by the time the drag is recognized.
                startOffset = max(scrollView.contentOffset.y + pan.translation(in: nil).y, -scrollView.adjustedContentInset.top)
                lastOffset = startOffset
                move(with: pan, in: scrollView)
            case .changed:
                move(with: pan, in: scrollView)
            case .ended:
                isTracking = false
                if isMovingPanel { hold(scrollView, at: lastOffset) }
                sheet.endContentDrag(velocity: isMovingPanel ? pan.velocity(in: nil).y : 0)
            case .cancelled, .failed:
                isTracking = false
                sheet.settle()
            default:
                break
            }
        }

        private func move(with pan: UIPanGestureRecognizer, in scrollView: UIScrollView) {
            // Window coordinates: the scroll view itself moves along with the panel.
            let translation = pan.translation(in: nil).y
            let delta = translation - lastTranslation
            lastTranslation = translation
            guard delta != 0 else {
                if isMovingPanel { hold(scrollView, at: lastOffset) }
                return
            }
            let top = -scrollView.adjustedContentInset.top
            let isAtTop = scrollView.contentOffset.y <= top + 0.5
            isMovingPanel = sheet.contentDragged(by: delta, contentIsAtTop: isAtTop)
            if isMovingPanel {
                // The scroll view has already reacted to this movement; put the content back.
                let held = delta > 0 ? top : max(lastOffset, top)
                hold(scrollView, at: held)
                // It positions content by the drag's total distance, so take out the part the panel
                // used. Otherwise the content would jump when it starts to scroll.
                lastTranslation = startOffset - held
                pan.setTranslation(CGPoint(x: pan.translation(in: nil).x, y: lastTranslation), in: nil)
            }
            lastOffset = scrollView.contentOffset.y
        }

        /// Also stops any momentum the scroll view has started.
        private func hold(_ scrollView: UIScrollView, at y: CGFloat) {
            scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: y), animated: false)
        }
    }
}
