import SwiftUI
import AVFoundation
import Vision
import PhotosUI
import Observation

/// Detected quadrilateral in SwiftUI top-left normalized coordinates (0...1) for live camera framing guide.
struct LivePhotoQuad: Equatable {
    let topLeft: CGPoint
    let topRight: CGPoint
    let bottomRight: CGPoint
    let bottomLeft: CGPoint
}

/// Manages `AVCaptureSession`, live rectangle preview tracking, and high-res still photo capture.
@Observable
@MainActor
final class PhysicalPhotoCameraModel: NSObject {
    var authorizationDenied: Bool = false
    var isCameraUnavailable: Bool = false
    var isCapturing: Bool = false
    var detectedQuad: LivePhotoQuad? = nil
    var isFlashOn: Bool = false

    private final class CameraPipelineBox: @unchecked Sendable {
        let session = AVCaptureSession()
        let photoOutput = AVCapturePhotoOutput()
        let videoOutput = AVCaptureVideoDataOutput()
        var isConfigured: Bool = false
        var lastFrameAnalysisTime: CFAbsoluteTime = 0
    }

    private nonisolated let pipeline = CameraPipelineBox()
    var session: AVCaptureSession { pipeline.session }
    private let sessionQueue = DispatchQueue(label: "com.voxframe.oldPhotoScanner.session")
    private let visionQueue = DispatchQueue(label: "com.voxframe.oldPhotoScanner.vision", qos: .userInitiated)
    private var captureCompletion: ((UIImage?) -> Void)?

    func start() {
        #if targetEnvironment(simulator)
        isCameraUnavailable = true
        return
        #else
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureAndStartSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor in
                    guard let self else { return }
                    if granted {
                        self.configureAndStartSession()
                    } else {
                        self.authorizationDenied = true
                    }
                }
            }
        default:
            authorizationDenied = true
        }
        #endif
    }

    func stop() {
        let box = self.pipeline
        sessionQueue.async {
            if box.session.isRunning {
                box.session.stopRunning()
            }
        }
    }

    func capturePhoto(completion: @escaping (UIImage?) -> Void) {
        guard !isCapturing, !isCameraUnavailable, !authorizationDenied else {
            completion(nil)
            return
        }
        isCapturing = true
        captureCompletion = completion

        let settings = AVCapturePhotoSettings()
        if pipeline.photoOutput.supportedFlashModes.contains(.on) {
            settings.flashMode = isFlashOn ? .on : .off
        }
        pipeline.photoOutput.capturePhoto(with: settings, delegate: self)
    }

    private func configureAndStartSession() {
        let box = self.pipeline
        let vQueue = self.visionQueue
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !box.isConfigured {
                box.session.beginConfiguration()
                box.session.sessionPreset = .photo

                guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                      let input = try? AVCaptureDeviceInput(device: device),
                      box.session.canAddInput(input) else {
                    box.session.commitConfiguration()
                    Task { @MainActor in self.isCameraUnavailable = true }
                    return
                }
                box.session.addInput(input)

                if box.session.canAddOutput(box.photoOutput) {
                    box.session.addOutput(box.photoOutput)
                }

                box.videoOutput.alwaysDiscardsLateVideoFrames = true
                box.videoOutput.setSampleBufferDelegate(self, queue: vQueue)
                if box.session.canAddOutput(box.videoOutput) {
                    box.session.addOutput(box.videoOutput)
                    if let conn = box.videoOutput.connection(with: .video), conn.isVideoRotationAngleSupported(90) {
                        conn.videoRotationAngle = 90
                    }
                }

                box.session.commitConfiguration()
                box.isConfigured = true
            }

            if !box.session.isRunning {
                box.session.startRunning()
            }
        }
    }
}

extension PhysicalPhotoCameraModel: AVCapturePhotoCaptureDelegate {
    nonisolated func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        let image: UIImage? = {
            guard error == nil, let data = photo.fileDataRepresentation() else { return nil }
            return UIImage(data: data)
        }()
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isCapturing = false
            let handler = self.captureCompletion
            self.captureCompletion = nil
            handler?(image)
        }
    }
}

extension PhysicalPhotoCameraModel: AVCaptureVideoDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        let now = CFAbsoluteTimeGetCurrent()
        // Analyze ~5 frames/sec so live viewfinder stays buttery 60fps with minimal battery use
        guard now - pipeline.lastFrameAnalysisTime >= 0.20 else { return }
        pipeline.lastFrameAnalysisTime = now

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let request = VNDetectRectanglesRequest()
        request.minimumAspectRatio = 0.35
        request.maximumAspectRatio = 1.0
        request.minimumSize = 0.22
        request.quadratureTolerance = 28.0
        request.minimumConfidence = 0.58
        request.maximumObservations = 1

        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        try? handler.perform([request])

        let quad: LivePhotoQuad? = request.results?.first.map { obs in
            // Convert Vision bottom-left normalized coords -> SwiftUI top-left normalized coords
            LivePhotoQuad(
                topLeft: CGPoint(x: obs.topLeft.x, y: 1.0 - obs.topLeft.y),
                topRight: CGPoint(x: obs.topRight.x, y: 1.0 - obs.topRight.y),
                bottomRight: CGPoint(x: obs.bottomRight.x, y: 1.0 - obs.bottomRight.y),
                bottomLeft: CGPoint(x: obs.bottomLeft.x, y: 1.0 - obs.bottomLeft.y)
            )
        }

        Task { @MainActor [weak self] in
            self?.detectedQuad = quad
        }
    }
}

// MARK: - Camera Preview UIViewRepresentable

private struct ScannerCameraPreviewLayer: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewContainerView {
        let view = PreviewContainerView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewContainerView, context: Context) {
        uiView.previewLayer.session = session
    }

    final class PreviewContainerView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}

// MARK: - Elderly-Friendly Physical Old Photo Scanner View

struct OldPhotoScannerView: View {
    let onPhotoConfirmed: (_ image: UIImage, _ ocrDateClue: String?) -> Void
    let onDismiss: () -> Void

    @State private var camera = PhysicalPhotoCameraModel()
    @State private var isProcessingCapture: Bool = false
    @State private var processedResult: ProcessedScannedPhoto? = nil
    @State private var useEnhancedMode: Bool = true
    @State private var useCroppedMode: Bool = true
    @State private var fallbackPickerItem: PhotosPickerItem? = nil

    private var activePreviewImage: UIImage? {
        guard let result = processedResult else { return nil }
        if !useCroppedMode {
            return useEnhancedMode
                ? (OldPhotoEnhancerService.applyGentleOldPhotoEnhancement(to: result.originalImage) ?? result.originalImage)
                : result.originalImage
        }
        return useEnhancedMode ? result.enhancedImage : result.flattenedImage
    }

    var body: some View {
        ZStack {
            if let result = processedResult, let displayImg = activePreviewImage {
                reviewCapturedPhotoView(result: result, displayImage: displayImg)
                    .transition(.opacity)
            } else {
                liveCameraScannerView
                    .transition(.opacity)
            }

            if isProcessingCapture {
                ZStack {
                    Color.black.opacity(0.55)
                        .ignoresSafeArea()
                    VStack(spacing: 14) {
                        ProgressView()
                            .scaleEffect(1.35)
                            .tint(AppTheme.accentLight)
                        Text(L("正在自动裁边摆正老照片...", "Straightening & cropping photo..."))
                            .font(.system(size: 17.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 26)
                    .padding(.vertical, 22)
                    .background(Color.black.opacity(0.75))
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                .transition(.opacity)
            }
        }
        .onAppear {
            camera.start()
        }
        .onDisappear {
            camera.stop()
        }
        .onChange(of: fallbackPickerItem) { _, newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self),
                   let img = UIImage(data: data) {
                    await processRawPhoto(img)
                }
                fallbackPickerItem = nil
            }
        }
    }

    // MARK: - Live Scanner View

    private var liveCameraScannerView: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if camera.isCameraUnavailable || camera.authorizationDenied {
                VStack(spacing: 20) {
                    Spacer()
                    Image(systemName: camera.authorizationDenied ? "camera.fill" : "photo.on.rectangle.angled")
                        .font(.system(size: 46, weight: .light))
                        .foregroundStyle(AppTheme.accentLight)

                    Text(camera.authorizationDenied
                         ? L("请先允许使用相机", "Camera Access Needed")
                         : L("当前设备暂不支持实时相机", "Live Camera Unavailable"))
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)

                    Text(camera.authorizationDenied
                         ? L("请在手机「设置 -> 隐私 -> 相机」中打开 VoxFrame 权限，就能翻拍桌面纸质老照片啦。",
                             "Enable Camera access for VoxFrame in Settings → Privacy → Camera to scan printed photos.")
                         : L("您可以直接从相册选一张拍好的老照片，我同样会自动帮您裁边摆正和褪色提亮！",
                             "Pick a photo of a print from your library and I'll auto-crop, straighten, and enhance it for you!"))
                        .font(.system(size: 16.5))
                        .foregroundStyle(.white.opacity(0.82))
                        .multilineTextAlignment(.center)
                        .lineSpacing(5)
                        .padding(.horizontal, 32)

                    let pickPhotoAutoCropLabel = L("选一张照片体验自动裁边摆正", "Pick Photo to Auto-Crop")
                    PhotosPicker(selection: $fallbackPickerItem, matching: .images) {
                        HStack(spacing: 8) {
                            Image(systemName: "wand.and.stars")
                                .font(.system(size: 18, weight: .semibold))
                            Text(pickPhotoAutoCropLabel)
                                .font(.system(size: 17.5, weight: .bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 22)
                        .frame(height: 54)
                        .background(AppTheme.accentGradient)
                        .clipShape(Capsule())
                    }

                    Spacer()
                }
            } else {
                ScannerCameraPreviewLayer(session: camera.session)
                    .ignoresSafeArea()

                // Live detected photo quadrilateral guide
                GeometryReader { geo in
                    if let quad = camera.detectedQuad {
                        Path { path in
                            let p1 = CGPoint(x: quad.topLeft.x * geo.size.width, y: quad.topLeft.y * geo.size.height)
                            let p2 = CGPoint(x: quad.topRight.x * geo.size.width, y: quad.topRight.y * geo.size.height)
                            let p3 = CGPoint(x: quad.bottomRight.x * geo.size.width, y: quad.bottomRight.y * geo.size.height)
                            let p4 = CGPoint(x: quad.bottomLeft.x * geo.size.width, y: quad.bottomLeft.y * geo.size.height)
                            path.move(to: p1)
                            path.addLine(to: p2)
                            path.addLine(to: p3)
                            path.addLine(to: p4)
                            path.closeSubpath()
                        }
                        .fill(AppTheme.accentLight.opacity(0.16))
                        .overlay(
                            Path { path in
                                let p1 = CGPoint(x: quad.topLeft.x * geo.size.width, y: quad.topLeft.y * geo.size.height)
                                let p2 = CGPoint(x: quad.topRight.x * geo.size.width, y: quad.topRight.y * geo.size.height)
                                let p3 = CGPoint(x: quad.bottomRight.x * geo.size.width, y: quad.bottomRight.y * geo.size.height)
                                let p4 = CGPoint(x: quad.bottomLeft.x * geo.size.width, y: quad.bottomLeft.y * geo.size.height)
                                path.move(to: p1)
                                path.addLine(to: p2)
                                path.addLine(to: p3)
                                path.addLine(to: p4)
                                path.closeSubpath()
                            }
                            .stroke(AppTheme.accentLight, style: StrokeStyle(lineWidth: 3, lineJoin: .round))
                        )
                        .animation(.easeOut(duration: 0.16), value: quad)
                    }
                }
                .allowsHitTesting(false)
                .ignoresSafeArea()
            }

            // Top bar + Elder-friendly anti-glare tip + Big Shutter Controls
            VStack(spacing: 0) {
                HStack {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onDismiss()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 16, weight: .bold))
                            Text(L("返回", "Back"))
                                .font(.system(size: 17, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 15)
                        .frame(height: 44)
                        .background(Color.black.opacity(0.46))
                        .clipShape(Capsule())
                    }

                    Spacer()

                    if !camera.isCameraUnavailable && !camera.authorizationDenied {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            camera.isFlashOn.toggle()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: camera.isFlashOn ? "bolt.fill" : "bolt.slash")
                                    .font(.system(size: 15, weight: .semibold))
                                Text(camera.isFlashOn ? L("补光开", "Flash On") : L("补光关", "Flash Off"))
                                    .font(.system(size: 15, weight: .semibold))
                            }
                            .foregroundStyle(camera.isFlashOn ? AppTheme.accentLight : .white)
                            .padding(.horizontal, 14)
                            .frame(height: 44)
                            .background(Color.black.opacity(0.46))
                            .clipShape(Capsule())
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)

                if !camera.isCameraUnavailable && !camera.authorizationDenied {
                    VStack(spacing: 5) {
                        HStack(spacing: 6) {
                            Image(systemName: camera.detectedQuad != nil ? "checkmark.circle.fill" : "viewfinder")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(camera.detectedQuad != nil ? Color(red: 0.36, green: 0.88, blue: 0.56) : AppTheme.accentLight)
                            Text(camera.detectedQuad != nil
                                 ? L("已自动框住老照片，点下方大圆钮拍照", "Photo framed — tap the shutter button below")
                                 : L("请把纸质老照片平放桌上对准画面", "Place the printed photo flat inside the frame"))
                                .font(.system(size: 15.5, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Text(L(
                            "如果灯光反光，稍微斜着拍也没关系，我会自动帮您拉平裁边",
                            "Tilt slightly to avoid glare — I'll flatten and crop it automatically"
                        ))
                            .font(.system(size: 13.5))
                            .foregroundStyle(.white.opacity(0.86))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .background(Color.black.opacity(0.56))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
                }

                Spacer()

                if !camera.isCameraUnavailable && !camera.authorizationDenied {
                    VStack(spacing: 12) {
                        Button {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            camera.capturePhoto { img in
                                guard let img else { return }
                                Task {
                                    await processRawPhoto(img)
                                }
                            }
                        } label: {
                            ZStack {
                                Circle()
                                    .strokeBorder(.white, lineWidth: 5)
                                    .frame(width: 82, height: 82)
                                Circle()
                                    .fill(AppTheme.accentGradient)
                                    .frame(width: 68, height: 68)
                                Image(systemName: "camera.fill")
                                    .font(.system(size: 26, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .buttonStyle(ScalePressButtonStyle())
                        .disabled(camera.isCapturing || isProcessingCapture)

                        Text(L("点击拍下老照片", "Tap to Capture Photo"))
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.92))
                    }
                    .padding(.bottom, 34)
                }
            }
        }
    }

    // MARK: - Post-Capture Warm Paper Review Screen

    private func reviewCapturedPhotoView(result: ProcessedScannedPhoto, displayImage: UIImage) -> some View {
        ZStack {
            AppTheme.background.ignoresSafeArea()

            VStack(spacing: 16) {
                HStack(spacing: 8) {
                    Text(L("翻拍效果确认", "Review Scan"))
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer()
                    if result.didDetectRectangle {
                        Label(L("已自动裁边摆正", "Auto-Cropped"), systemImage: "checkmark.seal.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color(red: 0.16, green: 0.58, blue: 0.34))
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color(red: 0.91, green: 0.97, blue: 0.93))
                            .clipShape(Capsule())
                            .fixedSize()
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)

                if let clue = result.ocrDateClue, !clue.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "calendar.badge.clock")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(AppTheme.accent)
                        Text(L("发现照片上的年代印记：\(clue)", "Date stamp found: \(clue)"))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(AppTheme.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(AppTheme.accentSoftFill)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(.horizontal, 20)
                }

                // Polaroid preview frame
                VStack(spacing: 0) {
                    Image(uiImage: displayImage)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .padding(12)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.08), radius: 14, y: 6)
                .padding(.horizontal, 20)
                .frame(maxHeight: .infinity)

                // Elderly-friendly 1-tap toggle switches (Enhancement & Auto-crop)
                HStack(spacing: 10) {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        useEnhancedMode.toggle()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: useEnhancedMode ? "sparkles" : "circle")
                                .font(.system(size: 15, weight: .semibold))
                            Text(useEnhancedMode ? L("褪色清晰增强：开", "Enhance: On") : L("褪色清晰增强：关", "Enhance: Off"))
                                .font(.system(size: 15, weight: .semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                        }
                        .foregroundStyle(useEnhancedMode ? AppTheme.accent : AppTheme.secondaryText)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(useEnhancedMode ? AppTheme.accentSoftFill : AppTheme.cardSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(useEnhancedMode ? AppTheme.accent.opacity(0.45) : AppTheme.cardBorder, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)

                    if result.didDetectRectangle {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            useCroppedMode.toggle()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: useCroppedMode ? "crop" : "arrow.uturn.backward")
                                    .font(.system(size: 15, weight: .semibold))
                                Text(useCroppedMode ? L("已裁边摆正", "Auto-Cropped") : L("使用未裁原图", "Original"))
                                    .font(.system(size: 15, weight: .semibold))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.82)
                            }
                            .foregroundStyle(AppTheme.primaryText)
                            .padding(.horizontal, 10)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(AppTheme.cardSurface)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)

                HStack(spacing: 12) {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                            processedResult = nil
                        }
                    } label: {
                        Text(L("重拍一张", "Retake"))
                            .font(.system(size: 17.5, weight: .semibold))
                            .foregroundStyle(AppTheme.primaryText)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                            .background(AppTheme.surfaceMuted)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(ScalePressButtonStyle())

                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        onPhotoConfirmed(displayImage, result.ocrDateClue)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 18, weight: .semibold))
                            Text(L("用这张开始聊", "Use Photo"))
                                .font(.system(size: 17.5, weight: .bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(AppTheme.accentGradient)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .shadow(color: AppTheme.accent.opacity(0.28), radius: 10, y: 4)
                    }
                    .buttonStyle(ScalePressButtonStyle())
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 22)
            }
        }
    }

    private func processRawPhoto(_ raw: UIImage) async {
        withAnimation(.easeInOut(duration: 0.18)) {
            isProcessingCapture = true
        }
        let processed = await OldPhotoEnhancerService.processCapturedPhysicalPhoto(raw)
        await MainActor.run {
            useEnhancedMode = true
            useCroppedMode = processed.didDetectRectangle
            withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                isProcessingCapture = false
                processedResult = processed
            }
        }
    }
}
