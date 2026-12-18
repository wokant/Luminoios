import SwiftUI
import PDFKit
import ImageIO

enum PrivateReportResource: Equatable {
    case report(PublishedReportAudience, String)
    case document(String, String)
}

struct PrivateReportViewer: View {
    @Environment(\.publishedReportsRepository) private var repository
    @Environment(\.scenePhase) private var phase
    @Environment(\.locale) private var locale
    let schoolID: String
    let resource: PrivateReportResource
    @State private var data: Data?
    @State private var failed = false
    @State private var retry = 0

    var body: some View {
        Group {
            if phase != .active { Color(uiColor: .systemBackground) }
            else if let data {
                switch resource {
                case .report: PrivatePDFView(data: data)
                case .document:
                    if let image = boundedImage(data) {
                        Image(uiImage: image).resizable().scaledToFit().accessibilityLabel(Text("Documento"))
                    } else { Text(locale.identifier.hasPrefix("en") ? "Document unavailable" : "Documento no disponible") }
                }
            } else if failed {
                Button(locale.identifier.hasPrefix("en") ? "Retry" : "Reintentar") { retry += 1 }
            } else { ProgressView() }
        }
        .task(id: "\(schoolID)|\(resource)|\(phase)|\(retry)") {
            clear()
            guard phase == .active else { return }
            do {
                guard let repository else { throw HTTPClientError.invalidResponse }
                var result: Data
                switch resource {
                case let .report(audience, id):
                    result = try await repository.privateReport(schoolID: schoolID, audience: audience, id: id)
                    guard result.starts(with: Data("%PDF-".utf8)) else { throw HTTPClientError.invalidResponse }
                case let .document(id, version):
                    result = try await repository.privateDocument(schoolID: schoolID, documentID: id, versionID: version)
                }
                guard !Task.isCancelled else {
                    result.resetBytes(in: 0..<result.count)
                    return
                }
                data = result
            } catch { if !Task.isCancelled { failed = true } }
        }
        .onDisappear { clear() }
    }

    private func clear() {
        if var bytes = data {
            data = nil
            bytes.resetBytes(in: 0..<bytes.count)
        }
        failed = false
    }

    private func boundedImage(_ data: Data) -> UIImage? {
        let jpeg = data.starts(with: [0xff, 0xd8, 0xff])
        let png = data.starts(with: [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])
        guard jpeg || png, let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 8192, height <= 8192,
              width * height <= 16_000_000 else { return nil }
        return UIImage(data: data)
    }
}

private final class ReadOnlyPDFView: PDFView {
    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool { false }
    override func perform(_ action: PDFAction) {
        if action is PDFActionGoTo { super.perform(action) }
    }
}

private struct PrivatePDFView: UIViewRepresentable {
    let data: Data
    func makeUIView(context: Context) -> PDFView {
        let view = ReadOnlyPDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.document = PDFDocument(data: data)
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {}
    static func dismantleUIView(_ view: PDFView, coordinator: ()) {
        view.clearSelection()
        view.document = nil
    }
}
