import AppKit
import NotchPalCore
import Vision

/// Reads the text in a picture. The recognition is part of macOS and runs on
/// this Mac.
enum TextRecognition {
    static func read(_ input: URL, keepsLines: Bool) throws -> String {
        let image = try ImageConversion.load(input)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        try VNImageRequestHandler(cgImage: image).perform([request])
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        guard !lines.isEmpty else { throw ToolError("No text was found in this image.") }
        return lines.joined(separator: keepsLines ? "\n" : " ")
    }
}
