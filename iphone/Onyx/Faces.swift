import ImageIO
import SwiftUI
import UIKit
import Vision

/// Onyx's own watch faces. The order is part of the protocol, see Faces.kt: a choice travels as face * colours + colour.
enum OnyxFace: Int, CaseIterable, Identifiable {
    case clear, stack, classic, photo
    var id: Int { rawValue }
    var name: String { switch self { case .clear: "clear"; case .stack: "stack"; case .classic: "classic"; case .photo: "photo" } }
    var title: String { switch self { case .clear: "Clear"; case .stack: "Stack"; case .classic: "Classic"; case .photo: "Photo" } }
}

enum FaceColour: Int, CaseIterable, Identifiable {
    case mint, sky, coral, gold, lilac
    var id: Int { rawValue }
    var name: String { switch self { case .mint: "mint"; case .sky: "sky"; case .coral: "coral"; case .gold: "gold"; case .lilac: "lilac" } }
    var color: Color {
        switch self {
        case .mint: Color(red: 0.50, green: 0.89, blue: 0.71)
        case .sky: Color(red: 0.53, green: 0.77, blue: 1.00)
        case .coral: Color(red: 1.00, green: 0.58, blue: 0.52)
        case .gold: Color(red: 0.96, green: 0.78, blue: 0.37)
        case .lilac: Color(red: 0.78, green: 0.68, blue: 1.00)
        }
    }
}

struct FaceChoice: Equatable {
    var face: OnyxFace, colour: FaceColour
    init(_ face: OnyxFace, _ colour: FaceColour) { self.face = face; self.colour = colour }
    init?(number: Int) {
        guard number >= 0, let f = OnyxFace(rawValue: number / FaceColour.allCases.count), let c = FaceColour(rawValue: number % FaceColour.allCases.count) else { return nil }
        face = f; colour = c
    }
    var number: Int { face.rawValue * FaceColour.allCases.count + colour.rawValue }
    /// The picture in the asset catalogue, drawn from the same source as the face itself.
    var picture: String { "face-\(face.name)-\(colour.name)" }
}

/// What the Onyx tile shows. A choice travels as one number, a bit for each line, see GlanceTileService.kt.
enum TileLine: Int, CaseIterable, Identifiable {
    case steps, heart, battery, music, link
    static let most = 3
    static let first = 7
    var id: Int { rawValue }
    var bit: Int { 1 << rawValue }
    var title: String { switch self { case .steps: "Steps today"; case .heart: "Heart rate"; case .battery: "Watch battery"; case .music: "Song on this iPhone"; case .link: "Link to this iPhone" } }
    var caption: String { switch self { case .steps: "steps today"; case .heart: "heart rate"; case .battery: "watch battery"; case .music: "on the iPhone"; case .link: "iPhone" } }
    var icon: String { switch self { case .steps: "figure.walk"; case .heart: "heart.fill"; case .battery: "battery.75percent"; case .music: "music.note"; case .link: "link" } }
    var badge: Color { switch self { case .steps: Badge.green; case .heart: Badge.red; case .battery: Badge.orange; case .music: Badge.violet; case .link: Badge.blue } }
    var color: Color { switch self { case .steps: FaceColour.mint.color; case .heart: FaceColour.coral.color; case .battery: FaceColour.gold.color; case .music: FaceColour.lilac.color; case .link: FaceColour.sky.color } }
    static func chosen(_ number: Int) -> [TileLine] { Array(allCases.filter { number & $0.bit != 0 }.prefix(most)) }
}

/// The picture for the photo face. It is made small here, stays on this iPhone, and goes to the watch over Bluetooth only.
enum WatchPhoto {
    static let side = 450
    private static let limit = 45_000
    private static var file: URL { URL.applicationSupportDirectory.appending(path: "watchphoto.jpg") }

    /// Nil before any choice. Empty after the photo was removed, so the watch removes it too.
    static func load() -> Data? { try? Data(contentsOf: file) }
    static func save(_ d: Data) {
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try? d.write(to: file, options: .atomic)
    }

    /// A round-screen square of the photo, placed around the people in it. Drawing it again leaves its place and date behind.
    static func prepare(_ d: Data) -> Data? {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1800]
        guard let source = CGImageSourceCreateWithData(d as CFData, nil), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let size = CGSize(width: image.width, height: image.height)
        guard let part = image.cropping(to: square(in: size, around: people(in: image, size))) else { return nil }
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let small = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            UIImage(cgImage: part).draw(in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        for quality in stride(from: 0.85, through: 0.25, by: -0.1) {
            if let j = small.jpegData(compressionQuality: quality), j.count <= limit { return j }
        }
        return small.jpegData(compressionQuality: 0.15)
    }

    /// The largest square that fits, with the middle of `focus` as near its middle as the edges allow.
    static func square(in size: CGSize, around focus: CGRect?) -> CGRect {
        let s = min(size.width, size.height).rounded(.down)
        let middle = focus.map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGPoint(x: size.width / 2, y: size.height / 2)
        return CGRect(x: min(max(0, middle.x - s / 2), size.width - s).rounded(.down), y: min(max(0, middle.y - s / 2), size.height - s).rounded(.down), width: s, height: s)
    }

    private static func people(in image: CGImage, _ size: CGSize) -> CGRect? {
        let ask = VNDetectFaceRectanglesRequest()
        try? VNImageRequestHandler(cgImage: image).perform([ask])
        guard let found = ask.results, let first = found.first else { return nil }
        let all = found.dropFirst().reduce(first.boundingBox) { $0.union($1.boundingBox) }
        // Vision counts from the bottom left.
        return CGRect(x: all.minX * size.width, y: (1 - all.maxY) * size.height, width: all.width * size.width, height: all.height * size.height)
    }
}
