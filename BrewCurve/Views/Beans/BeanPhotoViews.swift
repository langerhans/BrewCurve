import AVFoundation
import SwiftUI
import PhotosUI
import UIKit

/// A bean's photo, or a drawn bag when there is none.
struct BeanThumbnail: View {
    let photo: Data?
    let roast: RoastLevel
    var process: ProcessMethod = .other
    var size: CGFloat = 44
    /// Tapping a real photo opens it full screen.
    var zoomable = false
    @State private var showFull = false

    private var canZoom: Bool { zoomable && photo.flatMap { BeanPhotoCache.image(for: $0) } != nil }

    var body: some View {
        thumbnail
            .contentShape(Rectangle())
            .onTapGesture { showFull = true }
            // Without a photo to open, a tap belongs to the row or button around it.
            .allowsHitTesting(canZoom)
            .fullScreenCover(isPresented: $showFull) {
                if let photo, let image = BeanPhotoCache.image(for: photo) {
                    BeanPhotoViewer(image: image) { showFull = false }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(canZoom ? tr("Bean photo") : "")
            .accessibilityHidden(!canZoom)
            .accessibilityAddTraits(canZoom ? .isButton : [])
    }

    private var thumbnail: some View {
        Group {
            if let photo, let image = BeanPhotoCache.image(for: photo) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                BeanBagArt(roast: roast, process: process)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
    }
}

/// A bean's photo full screen: pinch to zoom, drag when zoomed, double tap to reset, tap or ✕ to close.
struct BeanPhotoViewer: View {
    let image: UIImage
    var onClose: () -> Void
    @State private var scale: CGFloat = 1
    @State private var baseScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var baseOffset: CGSize = .zero

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .scaleEffect(scale)
                .offset(offset)
                .gesture(
                    MagnifyGesture()
                        .onChanged { scale = min(max(baseScale * $0.magnification, 1), 6) }
                        .onEnded { _ in
                            baseScale = scale
                            if scale == 1 { offset = .zero; baseOffset = .zero }
                        }
                )
                .simultaneousGesture(
                    DragGesture()
                        .onChanged { if scale > 1 { offset = CGSize(width: baseOffset.width + $0.translation.width,
                                                                    height: baseOffset.height + $0.translation.height) } }
                        .onEnded { _ in baseOffset = offset }
                )
                .onTapGesture(count: 2) {
                    withAnimation { scale = 1; baseScale = 1; offset = .zero; baseOffset = .zero }
                }
                .onTapGesture { if scale == 1 { onClose() } }
            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill")
                    .font(.title)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .black.opacity(0.5))
                    .padding()
            }
            .accessibilityLabel(tr("Close"))
        }
    }
}

/// A coffee bean on a background from light honey to roasted umber.
struct BeanPlaceholder: View {
    let roast: RoastLevel

    static func tint(_ roast: RoastLevel) -> Color { Palette.color(hex(roast)) }

    /// 0xRRGGBB, also for the widgets.
    static func hex(_ roast: RoastLevel) -> UInt32 {
        switch roast {
        case .light: return 0xDBAB66
        case .mediumLight: return 0xC2874A
        case .medium: return 0xA36B38
        case .mediumDark: return 0x784D2B
        case .dark: return 0x4F3321
        }
    }

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                Self.tint(roast).opacity(0.25)
                ZStack {
                    Ellipse().fill(Self.tint(roast).gradient)
                    // The bean's crease.
                    Path { path in
                        let w = side * 0.34, h = side * 0.5
                        path.move(to: CGPoint(x: w / 2, y: 0))
                        path.addCurve(to: CGPoint(x: w / 2, y: h),
                                      control1: CGPoint(x: w * 0.15, y: h * 0.35),
                                      control2: CGPoint(x: w * 0.85, y: h * 0.65))
                    }
                    .stroke(Color.black.opacity(0.35), style: StrokeStyle(lineWidth: max(side * 0.035, 1), lineCap: .round))
                    .frame(width: side * 0.34, height: side * 0.5)
                }
                .frame(width: side * 0.42, height: side * 0.6)
                .rotationEffect(.degrees(28))
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

/// Decoded photos by data, so lists don't decode the same JPEG on every redraw.
enum BeanPhotoCache {
    private static let cache: NSCache<NSData, UIImage> = {
        let cache = NSCache<NSData, UIImage>()
        cache.countLimit = 60
        return cache
    }()

    static func image(for data: Data) -> UIImage? {
        let key = data as NSData
        if let image = cache.object(forKey: key) { return image }
        guard let image = BeanPhoto.image(from: data) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    private static let colors = NSCache<NSData, NSNumber>()

    /// The photo's strongest color, nil when it has none.
    static func color(for data: Data) -> Color? {
        let key = data as NSData
        if let known = colors.object(forKey: key) { return known.int64Value < 0 ? nil : Palette.color(known.uint32Value) }
        let found = BeanColor.prominent(photo: data)
        colors.setObject(NSNumber(value: found.map { Int64($0) } ?? -1), forKey: key)
        return found.map { Palette.color($0) }
    }
}

/// The system camera, for a photo of the bag. The presenter closes it in `onClose` (an environment `dismiss`
/// read from the coordinator isn't reliable and could close the bean editor instead).
struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    let onClose: () -> Void

    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onImage(image) }
            parent.onClose()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.onClose() }
    }
}

/// Photo and label scan section of the bean editor.
struct BeanPhotoSection: View {
    @Binding var photo: Data?
    let roast: RoastLevel
    var process: ProcessMethod = .other
    /// Called with what the label scan found.
    let onScan: (LabelParser.Result) -> Void

    private enum Purpose { case photo, scan }

    @State private var pickerItem: PhotosPickerItem?
    @State private var showPicker = false
    @State private var showCamera = false
    @State private var purpose: Purpose = .photo
    @State private var scanning = false
    @State private var message: String?

    var body: some View {
        Section {
            HStack(spacing: 14) {
                BeanThumbnail(photo: photo, roast: roast, process: process, size: 104, zoomable: true)
                VStack(alignment: .leading, spacing: 8) {
                    Menu {
                        if CameraPicker.isAvailable {
                            Button { choose(.photo, camera: true) } label: { Label(tr("Take photo"), systemImage: "camera") }
                        }
                        Button { choose(.photo, camera: false) } label: { Label(tr("Choose photo"), systemImage: "photo") }
                        if photo != nil {
                            Button(role: .destructive) { photo = nil } label: { Label(tr("Remove photo"), systemImage: "trash") }
                        }
                    } label: {
                        Label(tr(photo == nil ? "Add photo" : "Change photo"), systemImage: "photo.badge.plus")
                    }
                    Menu {
                        if CameraPicker.isAvailable {
                            Button { choose(.scan, camera: true) } label: { Label(tr("Photograph the label"), systemImage: "camera") }
                        }
                        Button { choose(.scan, camera: false) } label: { Label(tr("Choose a photo"), systemImage: "photo") }
                    } label: {
                        if scanning {
                            HStack { ProgressView(); Text(tr("Reading label…")) }
                        } else {
                            Label(tr("Scan label"), systemImage: "text.viewfinder")
                        }
                    }
                    .disabled(scanning)
                    .accessibilityIdentifier("bean.scanLabel")
                }
                .font(.subheadline.weight(.semibold))
            }
            // On the row, not on the Section: a Section passes its modifiers on to every row, its header and its
            // footer, and several presenters bound to the same state close each other right away.
            .photosPicker(isPresented: $showPicker, selection: $pickerItem, matching: .images)
            .onChange(of: pickerItem) {
                guard let item = pickerItem else { return }
                pickerItem = nil
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = BeanPhoto.image(from: data) {
                        await handle(image)
                    }
                }
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker(onImage: { image in Task { await handle(image) } }, onClose: { showCamera = false })
                    .ignoresSafeArea()
            }
            if let message {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
        } header: {
            Text(tr("Photo"))
        } footer: {
            Text(tr("Scan label reads name, origin, process, varietal, roast date and weight from the bag. The text is recognized on this iPhone, nothing is uploaded. Check the fields afterwards."))
        }
    }

    private func choose(_ purpose: Purpose, camera: Bool) {
        self.purpose = purpose
        guard camera else { showPicker = true; return }
        // Ask for camera access first and only open the camera once it's granted, so a denied or pending
        // permission shows a hint instead of a camera that closes or crashes right away.
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            openCamera()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    if granted { openCamera() } else { message = Self.cameraDenied }
                }
            }
        default:
            message = Self.cameraDenied
        }
    }

    private static var cameraDenied: String {
        tr("BrewCurve may not use the camera. Allow it in Settings → BrewCurve → Camera, or choose a photo instead.")
    }

    private func openCamera() {
        guard CameraPicker.isAvailable, !showCamera else { return }
        // Let the menu finish closing before the camera is presented.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { showCamera = true }
    }

    @MainActor
    private func handle(_ image: UIImage) async {
        switch purpose {
        case .photo:
            photo = BeanPhoto.jpeg(from: image)
        case .scan:
            scanning = true
            message = nil
            let result = await LabelScanner.scan(image)
            scanning = false
            // The bag photo doubles as the bean's photo when there is none yet.
            if photo == nil { photo = BeanPhoto.jpeg(from: image) }
            if result.isEmpty {
                message = tr("No details found. Try a sharper photo, straight on and in good light.")
            } else {
                message = tr("Found {fields}.", ["fields": result.foundFields.joined(separator: ", ")])
                onScan(result)
            }
        }
    }
}
