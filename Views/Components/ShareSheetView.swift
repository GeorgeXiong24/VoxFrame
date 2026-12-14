import SwiftUI
import UIKit

/// Native iOS Share Sheet wrapper for forwarding/exporting generated `.docx` files from long-press menus.
struct ShareSheetView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

/// Identifiable wrapper so `.sheet(item:)` can cleanly present a shared file URL.
struct ShareableFileItem: Identifiable {
    let id = UUID()
    let url: URL
}
