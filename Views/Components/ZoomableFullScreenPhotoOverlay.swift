import SwiftUI
import UIKit

/// Full-screen edge-to-edge photo preview supporting:
/// - Smooth left/right horizontal swipe switching across multiple photos
/// - Native UIKit UIScrollView two-finger pinch-to-zoom (1x–5x) around finger midpoint
/// - Natural pan when zoomed + double-tap zoom-to-point / reset
/// - Single-tap dismiss when not zoomed + seamless black background over status/home bars
struct ZoomableFullScreenPhotoOverlay: View {
    let images: [UIImage]
    let initialIndex: Int
    var onIndexChanged: ((Int) -> Void)? = nil
    let onDismiss: () -> Void

    @State private var currentIndex: Int
    @State private var isZoomed: Bool = false
    @State private var zoomResetToken: Int = 0

    init(
        images: [UIImage],
        initialIndex: Int = 0,
        onIndexChanged: ((Int) -> Void)? = nil,
        onDismiss: @escaping () -> Void
    ) {
        self.images = images
        let clampedInitial = images.isEmpty ? 0 : min(max(initialIndex, 0), images.count - 1)
        self.initialIndex = clampedInitial
        self.onIndexChanged = onIndexChanged
        self.onDismiss = onDismiss
        _currentIndex = State(initialValue: clampedInitial)
    }

    init(image: UIImage, onDismiss: @escaping () -> Void) {
        self.init(images: [image], initialIndex: 0, onIndexChanged: nil, onDismiss: onDismiss)
    }

    private var hasMultiplePhotos: Bool {
        images.count > 1
    }

    private var displayIndex: Int {
        guard !images.isEmpty else { return 0 }
        return min(max(currentIndex, 0), images.count - 1)
    }

    var body: some View {
        ZStack {
            // Seamless full-bleed dark backdrop covering top status bar & bottom home bar
            Color.black
                .ignoresSafeArea()

            if !images.isEmpty {
                TabView(selection: $currentIndex) {
                    ForEach(Array(images.enumerated()), id: \.offset) { idx, img in
                        ZoomableImagePage(
                            image: img,
                            isActivePage: idx == displayIndex,
                            resetToken: zoomResetToken,
                            onZoomStateChanged: { zoomed in
                                if idx == displayIndex && isZoomed != zoomed {
                                    withAnimation(.easeOut(duration: 0.18)) {
                                        isZoomed = zoomed
                                    }
                                }
                            },
                            onSingleTap: {
                                if !isZoomed {
                                    onDismiss()
                                }
                            }
                        )
                        .ignoresSafeArea()
                        .tag(idx)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .ignoresSafeArea()
                .onChange(of: currentIndex) { _, newIndex in
                    let clamped = min(max(newIndex, 0), max(images.count - 1, 0))
                    if isZoomed {
                        withAnimation(.easeOut(duration: 0.18)) {
                            isZoomed = false
                        }
                    }
                    onIndexChanged?(clamped)
                }
            }

            // Floating top navigation bar (Return, Page Counter, Reset Zoom) & bottom hint
            VStack {
                ZStack {
                    HStack {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            onDismiss()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 18, weight: .semibold))
                                Text(L("返回", "Back"))
                                    .font(.system(size: 18, weight: .semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .frame(height: 46)
                            .background(Color.white.opacity(0.20))
                            .clipShape(Capsule())
                        }
                        .buttonStyle(ScalePressButtonStyle())

                        Spacer()

                        if isZoomed {
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                zoomResetToken += 1
                            } label: {
                                Text(L("还原大小", "Reset"))
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 15)
                                    .frame(height: 42)
                                    .background(Color.white.opacity(0.20))
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(ScalePressButtonStyle())
                            .transition(.opacity.combined(with: .scale(scale: 0.92)))
                        }
                    }

                    if hasMultiplePhotos {
                        Text("\(displayIndex + 1) / \(images.count)")
                            .font(.system(size: 16.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(height: 36)
                            .background(Color.white.opacity(0.18))
                            .clipShape(Capsule())
                            .allowsHitTesting(false)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)

                Spacer()

                if !isZoomed {
                    Text(hasMultiplePhotos
                         ? L("左右滑动切换照片 · 双指捏合放大 · 轻点返回", "Swipe to browse · Pinch to zoom · Tap to close")
                         : L("双指捏合可放大查看细节 · 轻点空白处返回", "Pinch to zoom · Tap anywhere to close"))
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.84))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Color.white.opacity(0.14))
                        .clipShape(Capsule())
                        .padding(.horizontal, 16)
                        .padding(.bottom, 18)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
        }
        // Only allow right-swipe dismiss on the first photo when not zoomed,
        // so swiping right on photo 2+ cleanly switches back to the previous photo.
        .interactiveEdgeDismiss(isEnabled: !isZoomed && displayIndex == 0) {
            onDismiss()
        }
    }
}

// MARK: - Native UIKit UIScrollView Zoomable Page (Zero Gesture Conflict with TabView Paging)

private struct ZoomableImagePage: UIViewRepresentable {
    let image: UIImage
    let isActivePage: Bool
    let resetToken: Int
    let onZoomStateChanged: (Bool) -> Void
    let onSingleTap: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onZoomStateChanged: onZoomStateChanged,
            onSingleTap: onSingleTap
        )
    }

    func makeUIView(context: Context) -> ZoomablePhotoScrollView {
        let scrollView = ZoomablePhotoScrollView()
        scrollView.backgroundColor = .clear
        scrollView.delegate = context.coordinator
        scrollView.minimumZoomScale = 1.0
        scrollView.maximumZoomScale = 5.0
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.bouncesZoom = true
        scrollView.bounces = true
        scrollView.alwaysBounceHorizontal = false
        scrollView.alwaysBounceVertical = false
        scrollView.decelerationRate = .fast
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.setImage(image)

        let doubleTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleDoubleTap(_:))
        )
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)

        let singleTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleSingleTap(_:))
        )
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)
        scrollView.addGestureRecognizer(singleTap)

        context.coordinator.scrollView = scrollView
        context.coordinator.lastResetToken = resetToken
        return scrollView
    }

    func updateUIView(_ uiView: ZoomablePhotoScrollView, context: Context) {
        context.coordinator.onZoomStateChanged = onZoomStateChanged
        context.coordinator.onSingleTap = onSingleTap

        if uiView.currentImage !== image {
            uiView.setImage(image)
        }

        // Automatically reset zoom when swiped away from this page
        if !isActivePage && uiView.zoomScale > 1.01 {
            uiView.setZoomScale(1.0, animated: false)
            uiView.centerImageView()
        }

        // Handle explicit "还原大小" button tap on active page
        if resetToken != context.coordinator.lastResetToken {
            context.coordinator.lastResetToken = resetToken
            if isActivePage && uiView.zoomScale > 1.01 {
                uiView.setZoomScale(1.0, animated: true)
            }
        }
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        weak var scrollView: ZoomablePhotoScrollView?
        var onZoomStateChanged: (Bool) -> Void
        var onSingleTap: () -> Void
        var lastResetToken: Int = 0
        private var lastReportedZoomed: Bool = false

        init(
            onZoomStateChanged: @escaping (Bool) -> Void,
            onSingleTap: @escaping () -> Void
        ) {
            self.onZoomStateChanged = onZoomStateChanged
            self.onSingleTap = onSingleTap
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            (scrollView as? ZoomablePhotoScrollView)?.imageView
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            guard let zoomView = scrollView as? ZoomablePhotoScrollView else { return }
            zoomView.centerImageView()
            let nowZoomed = scrollView.zoomScale > 1.04
            if nowZoomed != lastReportedZoomed {
                lastReportedZoomed = nowZoomed
                DispatchQueue.main.async { [weak self] in
                    self?.onZoomStateChanged(nowZoomed)
                }
            }
        }

        func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
            guard let zoomView = scrollView as? ZoomablePhotoScrollView else { return }
            if scale <= 1.02 {
                scrollView.setZoomScale(1.0, animated: true)
                zoomView.centerImageView()
            }
            let nowZoomed = scrollView.zoomScale > 1.04
            if nowZoomed != lastReportedZoomed {
                lastReportedZoomed = nowZoomed
                DispatchQueue.main.async { [weak self] in
                    self?.onZoomStateChanged(nowZoomed)
                }
            }
        }

        @objc func handleSingleTap(_ recognizer: UITapGestureRecognizer) {
            guard let scrollView else { return }
            if scrollView.zoomScale <= 1.04 {
                onSingleTap()
            }
        }

        @objc func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
            guard let scrollView else { return }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()

            if scrollView.zoomScale > 1.04 {
                scrollView.setZoomScale(1.0, animated: true)
            } else {
                let targetScale: CGFloat = 2.5
                let tapPoint = recognizer.location(in: scrollView.imageView)
                let width = scrollView.bounds.width / targetScale
                let height = scrollView.bounds.height / targetScale
                let zoomRect = CGRect(
                    x: tapPoint.x - width / 2.0,
                    y: tapPoint.y - height / 2.0,
                    width: width,
                    height: height
                )
                scrollView.zoom(to: zoomRect, animated: true)
            }
        }
    }
}

private final class ZoomablePhotoScrollView: UIScrollView {
    let imageView: UIImageView = {
        let iv = UIImageView()
        iv.contentMode = .scaleAspectFit
        iv.isUserInteractionEnabled = false
        return iv
    }()

    private(set) var currentImage: UIImage?
    private var lastLayoutBoundsSize: CGSize = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(imageView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setImage(_ image: UIImage) {
        currentImage = image
        imageView.image = image
        lastLayoutBoundsSize = .zero
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0 && bounds.height > 0 else { return }

        if bounds.size != lastLayoutBoundsSize {
            lastLayoutBoundsSize = bounds.size
            zoomScale = 1.0

            let fittedSize = aspectFitSize(for: currentImage?.size ?? bounds.size, in: bounds.size)
            imageView.frame = CGRect(origin: .zero, size: fittedSize)
            contentSize = fittedSize
            contentOffset = .zero
            centerImageView()
        } else {
            centerImageView()
        }
    }

    func centerImageView() {
        let boundsSize = bounds.size
        var frameToCenter = imageView.frame

        if frameToCenter.size.width < boundsSize.width {
            frameToCenter.origin.x = (boundsSize.width - frameToCenter.size.width) / 2.0
        } else {
            frameToCenter.origin.x = 0
        }

        if frameToCenter.size.height < boundsSize.height {
            frameToCenter.origin.y = (boundsSize.height - frameToCenter.size.height) / 2.0
        } else {
            frameToCenter.origin.y = 0
        }

        imageView.frame = frameToCenter
    }

    private func aspectFitSize(for imageSize: CGSize, in containerSize: CGSize) -> CGSize {
        guard imageSize.width > 0 && imageSize.height > 0 else { return containerSize }
        let widthRatio = containerSize.width / imageSize.width
        let heightRatio = containerSize.height / imageSize.height
        let scale = min(widthRatio, heightRatio)
        return CGSize(
            width: imageSize.width * scale,
            height: imageSize.height * scale
        )
    }
}
