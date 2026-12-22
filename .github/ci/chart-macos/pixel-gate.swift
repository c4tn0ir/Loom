import CoreGraphics
import Foundation
import ImageIO

struct GateFailure: Error, CustomStringConvertible {
    let description: String
    init(_ explanation: String) { description = explanation }
}

let states = ["default", "error-only", "error-over-loading", "loading-after-error", "ready", "ready-after-error"]
let themes = ["", "-dark"]
let width = 880, height = 840
let rowBytes = width * 4
let filePrefix = "chart-presentation-"

func decode(_ file: URL) throws -> Data {
    guard
        let png = CGImageSourceCreateWithURL(file as CFURL, nil),
        let type = CGImageSourceGetType(png),
        (type as String) == "public.png",
        CGImageSourceGetCount(png) == 1,
        let image = CGImageSourceCreateImageAtIndex(png, 0, nil),
        image.width == width, image.height == height,
        let color = CGColorSpace(name: CGColorSpace.sRGB),
        let frame = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                              bytesPerRow: rowBytes, space: color,
                              bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue |
                                  CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw GateFailure("Cannot decode expected 880x840 PNG: \(file.lastPathComponent)") }

    frame.setBlendMode(.copy)
    frame.interpolationQuality = .none
    frame.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
    guard let bytes = frame.makeImage()?.dataProvider?.data else {
        throw GateFailure("Cannot read decoded pixels: \(file.lastPathComponent)")
    }
    let pixels = bytes as Data
    guard pixels.count == rowBytes * height else { throw GateFailure("Unexpected row layout: \(file.lastPathComponent)") }
    return pixels
}

func varied(_ pixels: Data) -> Bool {
    let r = pixels[0], g = pixels[1], b = pixels[2], a = pixels[3]
    for at in stride(from: 4, to: pixels.count, by: 4) {
        if pixels[at] != r || pixels[at + 1] != g || pixels[at + 2] != b || pixels[at + 3] != a { return true }
    }
    return false
}

func inspect(_ directory: URL) throws -> [String: Data] {
    let expected = Set(themes.flatMap { theme in states.map { "\(filePrefix)\($0)\(theme).png" } })
    let images = try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.hasSuffix(".png") }
    guard Set(images) == expected, images.count == expected.count else { throw GateFailure("Expected exactly 12 screenshots") }
    var results: [String: Data] = [:]
    for theme in themes {
        for state in states {
            let key = state + theme
            let pixels = try decode(directory.appendingPathComponent(filePrefix + key + ".png"))
            guard varied(pixels) else { throw GateFailure("Uniform or blank screenshot: \(key)") }
            results[key] = pixels
        }
        let same = [("error-only", "error-over-loading"), ("default", "loading-after-error"), ("ready", "ready-after-error")]
        for (one, two) in same where results[one + theme] != results[two + theme] {
            throw GateFailure("Expected identical state pair: \(one)\(theme), \(two)\(theme)")
        }
        let distinct = [("default", "error-only"), ("default", "ready"), ("error-only", "ready")]
        for (one, two) in distinct where results[one + theme] == results[two + theme] {
            throw GateFailure("Two different states drew identically: \(one)\(theme), \(two)\(theme)")
        }
    }
    return results
}

do {
    let args = Array(CommandLine.arguments.dropFirst())
    guard args.count == 1 || args.count == 2 else { throw GateFailure("Pass one candidate folder and optionally one baseline folder") }
    let candidate = try inspect(URL(fileURLWithPath: args[0], isDirectory: true))
    if args.count == 2 {
        let baseline = try inspect(URL(fileURLWithPath: args[1], isDirectory: true))
        let changed = candidate.keys.sorted().filter { candidate[$0] != baseline[$0] }
        guard changed.isEmpty else { throw GateFailure("Changed decoded RGBA: " + changed.joined(separator: ", ")) }
    }
} catch {
    let line = Data(String(describing: error).utf8)
    FileHandle.standardError.write(line + Data([10]))
    exit(1)
}
