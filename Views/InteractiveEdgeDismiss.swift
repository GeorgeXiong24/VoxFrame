import SwiftUI

/// Environment flag indicating an interactive swipe-back gesture is currently active or just completed,
/// preventing underlying list cards or buttons from accidentally firing on finger lift.
private struct IsSwipeDismissActiveKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

extension EnvironmentValues {
    var isSwipeDismissActive: Bool {
        get { self[IsSwipeDismissActiveKey.self] }
        set { self[IsSwipeDismissActiveKey.self] = newValue }
    }
}

/// Reusable iOS-native-style right-swipe dismiss modifier.
/// Triggers from anywhere in the left half (0 ... 50% width) of the screen,
/// disables inner hit-testing the instant a horizontal swipe begins so buttons never accidentally fire on release.
struct InteractiveEdgeDismissModifier: ViewModifier {
    let isEnabled: Bool
    let onDismiss: () -> Void

    @State private var dragOffset: CGFloat = 0
    @State private var isTrackingEdgeDrag: Bool = false
    @State private var isCompletingDismiss: Bool = false
    @State private var containerWidth: CGFloat = 390

    private var suppressChildTaps: Bool {
        isTrackingEdgeDrag || isCompletingDismiss || dragOffset > 1
    }

    func body(content: Content) -> some View {
        let width = max(containerWidth, 1)
        let progress = max(0, min(1, dragOffset / width))

        content
            .environment(\.isSwipeDismissActive, suppressChildTaps)
            .allowsHitTesting(!suppressChildTaps)
            .background(
                GeometryReader { geo in
                    Color.clear
                        .onAppear {
                            if geo.size.width > 0 { containerWidth = geo.size.width }
                        }
                        .onChange(of: geo.size.width) { _, newWidth in
                            if newWidth > 0 { containerWidth = newWidth }
                        }
                }
            )
            .offset(x: dragOffset)
            .shadow(
                color: Color.black.opacity(dragOffset > 0 ? 0.14 * (1 - progress) : 0),
                radius: 20,
                x: -6,
                y: 0
            )
            .simultaneousGesture(
                DragGesture(minimumDistance: 10)
                    .onChanged { value in
                        guard isEnabled, !isCompletingDismiss else { return }

                        if !isTrackingEdgeDrag {
                            // Item 9: Trigger anywhere from the left 1/2 of the screen swiping rightward
                            if value.startLocation.x <= width * 0.5,
                               value.translation.width > 10,
                               abs(value.translation.width) > abs(value.translation.height) * 1.15 {
                                isTrackingEdgeDrag = true
                                UIApplication.dismissKeyboard()
                            } else {
                                return
                            }
                        }

                        dragOffset = max(0, value.translation.width)
                    }
                    .onEnded { value in
                        guard isTrackingEdgeDrag else { return }
                        isTrackingEdgeDrag = false

                        let shouldDismiss = value.translation.width > width * 0.24
                            || value.predictedEndTranslation.width > width * 0.42

                        if shouldDismiss {
                            isCompletingDismiss = true
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            withAnimation(.spring(response: 0.26, dampingFraction: 0.92)) {
                                dragOffset = width
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
                                var transaction = Transaction()
                                transaction.disablesAnimations = true
                                withTransaction(transaction) {
                                    onDismiss()
                                }
                                dragOffset = 0
                                isCompletingDismiss = false
                            }
                        } else {
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                                dragOffset = 0
                            }
                        }
                    }
            )
    }
}

extension View {
    func interactiveEdgeDismiss(isEnabled: Bool = true, onDismiss: @escaping () -> Void) -> some View {
        modifier(InteractiveEdgeDismissModifier(isEnabled: isEnabled, onDismiss: onDismiss))
    }
}
