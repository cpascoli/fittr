import Foundation
import ImageIO
import UIKit

/// Food photos as plain JPEG files beside the database, one per entry.
///
/// They stay out of SwiftData so the store remains small enough to copy and
/// open quickly, and so the photos can be read off the phone as ordinary files.
struct FoodPhotoStore: Sendable {
    let directory: URL

    static let shared = FoodPhotoStore(
        directory: URL.applicationSupportDirectory.appendingPathComponent("FoodPhotos", isDirectory: true)
    )

    /// Longest side of a stored photo. Enough to recognise a dish and judge a
    /// portion; a full camera frame is ten times the bytes for no extra answer.
    static let maxPixelSide: CGFloat = 1600

    func url(for fileName: String) -> URL {
        directory.appendingPathComponent(fileName)
    }

    /// Writes the JPEG and returns the file name to keep on the entry.
    func save(_ jpeg: Data, for entryID: UUID) throws -> String {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // A fresh name per save: replacing a photo then never overwrites the
        // file it is about to delete, and never shows a cached old one.
        let fileName = "\(entryID.uuidString)-\(UUID().uuidString.prefix(8)).jpg"
        try jpeg.write(to: url(for: fileName), options: .atomic)
        return fileName
    }

    func data(for fileName: String) -> Data? {
        try? Data(contentsOf: url(for: fileName))
    }

    func delete(_ fileName: String) {
        try? FileManager.default.removeItem(at: url(for: fileName))
    }

    /// Scales a picked or captured image down and encodes it for storage.
    /// Drawing it also bakes in the camera's orientation flag.
    static func jpegForStorage(_ image: UIImage) -> Data? {
        let longest = max(image.size.width, image.size.height)
        guard longest > 0 else { return nil }
        let scale = min(1, maxPixelSide / longest)
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let scaled = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return scaled.jpegData(compressionQuality: 0.75)
    }
}

extension FoodPhotoStore {
    /// A small decoded copy for lists, made off the main thread so scrolling a
    /// month of meals never waits on JPEG decoding.
    func thumbnail(for fileName: String, maxPixelSide: CGFloat) async -> UIImage? {
        let url = url(for: fileName)
        return await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSide,
            ]
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
            return UIImage(cgImage: image)
        }.value
    }

    /// When the picture was taken, from its EXIF data, so a photo snapped at
    /// the table and logged later still lands on the right time. EXIF carries
    /// wall-clock time, read here in the phone's current time zone.
    static func captureDate(ofImageData data: Data, timeZone: TimeZone = .current) -> Date? {
        guard
            let source = CGImageSourceCreateWithData(data as CFData, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any],
            let text = exif[kCGImagePropertyExifDateTimeOriginal] as? String
        else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter.date(from: text)
    }
}
