#if os(tvOS)
import SwiftUI
import UIKit
import ImageIO

enum TVSignBackdrop: String, CaseIterable {
    case solid, studio, aurora, nightSky, photo

    var title: LocalizedStringKey {
        switch self {
        case .solid: "Solid"
        case .studio: "Studio Light"
        case .aurora: "Aurora"
        case .nightSky: "Night Sky"
        case .photo: "Stock Photo"
        }
    }
}

struct TVBackdropView: View {
    let selection: TVSignBackdrop
    let base: Color
    let photo: UIImage?
    let blur: CGFloat
    let live: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                base
                switch selection {
                case .solid: EmptyView()
                case .studio: studio
                case .aurora:
                    if live && !reduceMotion {
                        TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { moment in
                            aurora(moment.date.timeIntervalSinceReferenceDate
                                .truncatingRemainder(dividingBy: 16) / 16)
                        }
                    } else {
                        aurora(0.32)
                    }
                case .nightSky: nightSky
                case .photo:
                    if let photo {
                        Image(uiImage: photo)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .scaleEffect(1 + blur / 220)
                            .blur(radius: blur)
                            .clipped()
                    } else {
                        studio
                    }
                }
                if selection != .solid {
                    Color.black.opacity(selection == .photo ? 0.52 : 0.34)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    // Palette and soft key-light treatment adapted from Calendar Play.
    private var studio: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.20, green: 0.39, blue: 0.41),
                                    Color(red: 0.085, green: 0.15, blue: 0.19),
                                    Color(red: 0.035, green: 0.055, blue: 0.065)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [.white.opacity(0.21), .clear], center: .topLeading,
                           startRadius: 0, endRadius: 740)
        }
    }

    // Fendoggo's slowly drifting three-by-three mesh, toned down behind type.
    private func aurora(_ phase: Double) -> some View {
        let angle = phase * 2 * Double.pi
        let p = Float(sin(angle))
        let q = Float(cos(angle))
        let points: [SIMD2<Float>] = [
            [0, 0], [0.5 + 0.14*p, 0], [1, 0],
            [0, 0.5 + 0.12*q], [0.5 + 0.15*q, 0.5 + 0.15*p], [1, 0.5 - 0.12*q],
            [0, 1], [0.5 - 0.14*p, 1], [1, 1]
        ]
        let colors = [
            Color(red: 0.12, green: 0.27, blue: 0.34), Color(red: 0.08, green: 0.17, blue: 0.32), Color(red: 0.19, green: 0.16, blue: 0.37),
            Color(red: 0.09, green: 0.35, blue: 0.34), Color(red: 0.145, green: 0.28, blue: 0.43), Color(red: 0.35, green: 0.20, blue: 0.33),
            Color(red: 0.05, green: 0.19, blue: 0.22), Color(red: 0.21, green: 0.23, blue: 0.34), Color(red: 0.13, green: 0.12, blue: 0.25)
        ]
        return MeshGradient(width: 3, height: 3, points: points, colors: colors)
    }

    // Ultimate #'s indigo gradient and stars, with no motion required to use it.
    private var nightSky: some View {
        ZStack {
            LinearGradient(colors: [
                Color(red: 0.05, green: 0.05, blue: 0.15),
                Color(red: 0.10, green: 0.10, blue: 0.25),
                Color(red: 0.20, green: 0.20, blue: 0.40)
            ], startPoint: .top, endPoint: .bottom)
            Canvas { context, size in
                for index in 0..<86 {
                    let u = Double((index * 137 + 91) % 997) / 997
                    let v = Double((index * 283 + 57) % 991) / 991
                    let radius = index.isMultiple(of: 9) ? 2.4 : 1.0
                    let rect = CGRect(x: u * size.width, y: v * size.height, width: radius * 2, height: radius * 2)
                    context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(index.isMultiple(of: 9) ? 0.68 : 0.35)))
                }
            }
        }
    }
}

struct TVStockPhoto: Decodable, Identifiable {
    struct Variant: Decodable { let url: URL; let width: Int; let height: Int }
    let id: String
    let title: String
    let credit: String
    let thumbnail: Variant
    let image: Variant

    static let endpoint = URL(string: "https://stockmedia.nathanfennel.com/v1/catalog.json")!
    static let host = "stockmedia.nathanfennel.com"

    private struct Catalog: Decodable {
        let schemaVersion: Int
        let photos: [TVStockPhoto]
    }

    static func publishedPhotoURL(_ url: URL) -> Bool {
        url.scheme == "https" && url.host == host && url.path.hasPrefix("/media/")
            && url.user == nil && url.password == nil && url.port == nil
    }

    static func catalog() async throws -> [TVStockPhoto] {
        let data = try await read(endpoint, maximum: 2_000_000, expectedMIME: "application/json")
        let index = try JSONDecoder().decode(Catalog.self, from: data)
        guard index.schemaVersion == 1 else { throw URLError(.cannotParseResponse) }
        var used = Set<String>()
        return index.photos.filter {
            let slug = $0.id
            return !slug.isEmpty && slug.utf8.count <= 64
                && slug.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
                && publishedPhotoURL($0.image.url) && publishedPhotoURL($0.thumbnail.url)
                && (1...4096).contains($0.image.width) && (1...4096).contains($0.image.height)
                && used.insert(slug).inserted
        }
    }

    func loadImage() async throws -> UIImage {
        let bytes = try await Self.read(image.url, maximum: 8_000_000, expectedMIME: "image/jpeg")
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1920
              ] as CFDictionary) else { throw URLError(.cannotDecodeContentData) }
        return UIImage(cgImage: cgImage)
    }

    func saveSelection(_ decoded: UIImage) {
        guard let path = try? Self.cacheDirectory(), let bytes = decoded.jpegData(compressionQuality: 0.84),
              bytes.count <= 4_000_000 else { return }
        // Pair identity and image bytes in a single atomic package.
        if let envelope = try? PropertyListSerialization.data(fromPropertyList: ["id": id, "jpeg": bytes],
                                                              format: .binary, options: 0) {
            try? envelope.write(to: path.appendingPathComponent("background.plist"), options: .atomic)
        }
    }

    static func savedSelection(id: String) -> UIImage? {
        guard !id.isEmpty, let path = try? cacheDirectory(),
              let bytes = try? Data(contentsOf: path.appendingPathComponent("background.plist")),
              let envelope = try? PropertyListSerialization.propertyList(from: bytes, options: [], format: nil) as? [String: Any],
              envelope["id"] as? String == id, let jpeg = envelope["jpeg"] as? Data else { return nil }
        return UIImage(data: jpeg)
    }

    private static func cacheDirectory() throws -> URL {
        let directory = try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask,
                                                    appropriateFor: nil, create: true)
            .appendingPathComponent("GiantTextTVBackdrop", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private static func read(_ url: URL, maximum: Int, expectedMIME: String) async throws -> Data {
        guard url == endpoint || publishedPhotoURL(url) else { throw URLError(.unsupportedURL) }
        let request = URLRequest(url: url, timeoutInterval: 12)
        let (bytes, response) = try await URLSession.shared.bytes(for: request, delegate: StockNoRedirect())
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let finalURL = http.url, finalURL == endpoint || publishedPhotoURL(finalURL),
              response.mimeType == expectedMIME, response.expectedContentLength <= maximum else {
            throw URLError(.badServerResponse)
        }
        var data = Data()
        for try await byte in bytes {
            guard data.count < maximum else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return data
    }
}
private final class StockNoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
#endif
