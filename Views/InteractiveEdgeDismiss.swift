import SwiftUI

/// Reusable iOS-native-style left-edge right-swipe dismiss modifier.
/// Attach to any pushed view or full-screen overlay so users can always swipe right from the left edge to go back.
struct InteractiveEdgeDismissModifier: ViewModifier {
    let isEnabled: Bool
    let onDismiss: () -> Void

    @State private var dragOffset: CGFloat = 0

    func body(content: Content) -> some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let progress = max(0, min(1, dragOffset / width))

            content
                .offset(x: dragOffset)
                .shadow(color: Color.black.opacity(dragOffset > 0 ? 0.16 * (1 - progress) : 0), radius: 22, x: -6, y: 0)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 12)
                        .onChanged { value in
                            guard isEnabled else { return }
                            guard value.startLocation.x <= 40,
                                  value.translation.width > 0,
                                  abs(value.translation.width) > abs(value.translation.height) * 1.1 else {
                                return
                            }
                            dragOffset = value.translation.width
                        }
                        .onEnded { value in
                            guard dragOffset > 0 else { return }
                            let shouldDismiss = value.translation.width > width * 0.26
                                || value.predictedEndTranslation.width > width * 0.48

                            if shouldDismiss {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                withAnimation(.spring(response: 0.34, dampingFraction: 0.88)) {
                                    dragOffset = width
                                }
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                                    onDismiss()
                                    dragOffset = 0
                                }
                            } else {
                                withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                                    dragOffset = 0
                                }
                            }
                        }
                )
        }
    }
}

extension View {
    func interactiveEdgeDismiss(isEnabled: Bool = true, onDismiss: @escaping () -> Void) -> some View {
        modifier(InteractiveEdgeDismissModifier(isEnabled: isEnabled, onDismiss: onDismiss))
    }
}
