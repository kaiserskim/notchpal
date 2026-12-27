import AppKit
import NotchPalCore

/// Reads files in a process of its own: this same program, started with special
/// arguments and inside a sandbox. A damaged or malicious file can then not
/// bring down the app or use its permission to control windows, a long document
/// does not freeze it, and the memory needed is gone afterwards.
struct ConversionHelper {
    private static let flag = "--convert-file"
    private static let errorPrefix = "NotchPal error: "

    let format: FileFormat
    let input: URL
    let output: URL

    init(format: FileFormat, input: URL, output: URL) {
        self.format = format
        self.input = input
        self.output = output
    }

    /// Nil if the app was started normally.
    init?(arguments: [String]) {
        guard arguments.count == 5, arguments[1] == Self.flag, let format = FileFormat(rawValue: arguments[2]) else { return nil }
        self.init(format: format, input: URL(fileURLWithPath: arguments[3]), output: URL(fileURLWithPath: arguments[4]))
    }

    func command(executable: URL) -> ToolCommand {
        ToolCommand(executable: executable.path, arguments: [Self.flag, format.rawValue, input.path, output.path])
    }

    /// The message for the user among everything the system frameworks print.
    static func message(in output: String) -> String? {
        output.split(separator: "\n").last { $0.hasPrefix(errorPrefix) }.map { String($0.dropFirst(errorPrefix.count)) }
    }

    @MainActor
    func run() -> Never {
        do {
            try convert()
            exit(EXIT_SUCCESS)
        } catch {
            FileHandle.standardError.write(Data("\n\(Self.errorPrefix)\(error.localizedDescription)\n".utf8))
            exit(EXIT_FAILURE)
        }
    }

    @MainActor
    private func convert() throws {
        switch FileKind(fileExtension: input.pathExtension) {
        case .image:
            try ImageConversion.convert(input, to: format, output: output)
        case .pdf:
            try PDFConversion.convert(input, to: format, output: output)
        case .document where format == .pdf:
            // Printing needs an application object, but nothing to show.
            NSApplication.shared.setActivationPolicy(.prohibited)
            try DocumentPrinter.writePDF(of: input, to: output)
        case .video:
            let (input, output, format) = (input, output, format)
            let finished = DispatchSemaphore(value: 0)
            let result = ResultBox()
            Task.detached {
                do { try await VideoConversion.convert(input, to: format, output: output) } catch { result.error = error }
                finished.signal()
            }
            finished.wait()
            if let error = result.error { throw error }
        default:
            throw ToolError("This conversion is not supported.")
        }
    }

    /// Written before the semaphore is signalled and read after.
    private final class ResultBox: @unchecked Sendable { var error: Error? }
}
