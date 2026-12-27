import AppKit
import NotchPalCore

/// Reads files in a process of its own: this same program, started with special
/// arguments and inside a sandbox. A damaged or malicious file can then not
/// bring down the app or use its permission to control windows, a long document
/// does not freeze it, and the memory needed is gone afterwards.
struct ConversionHelper {
    enum Job: Equatable {
        case convert(FileFormat)
        /// Several PDFs into one.
        case mergePDFs
        /// The text in a picture, into a text file.
        case readText(keepsLines: Bool)

        fileprivate static let names: [(name: String, job: Job)] = [
            ("merge-pdfs", .mergePDFs), ("read-lines", .readText(keepsLines: true)), ("read-text", .readText(keepsLines: false)),
        ] + FileFormat.allCases.map { ("to-" + $0.rawValue, .convert($0)) }
    }

    private static let flag = "--convert-file"
    private static let errorPrefix = "NotchPal error: "
    static let maximumInputs = 500

    let job: Job
    let inputs: [URL]
    let output: URL

    init(_ job: Job, inputs: [URL], output: URL) {
        self.job = job
        self.inputs = inputs
        self.output = output
    }

    /// Nil if the app was started normally.
    init?(arguments: [String]) {
        guard arguments.count >= 5, arguments[1] == Self.flag,
              let job = Job.names.first(where: { $0.name == arguments[2] })?.job else { return nil }
        self.init(job, inputs: arguments[4...].map { URL(fileURLWithPath: $0) }, output: URL(fileURLWithPath: arguments[3]))
    }

    func command(executable: URL) -> ToolCommand {
        let name = Job.names.first { $0.job == job }?.name ?? ""
        return ToolCommand(executable: executable.path, arguments: [Self.flag, name, output.path] + inputs.map(\.path))
    }

    /// The message for the user among everything the system frameworks print.
    static func message(in output: String) -> String? {
        output.split(separator: "\n").last { $0.hasPrefix(errorPrefix) }.map { String($0.dropFirst(errorPrefix.count)) }
    }

    @MainActor
    func run() -> Never {
        do {
            switch job {
            case .convert(let format): try convert(inputs[0], to: format)
            case .mergePDFs: try PDFConversion.merge(inputs, output: output)
            case .readText(let keepsLines):
                let text = try TextRecognition.read(inputs[0], keepsLines: keepsLines)
                try text.write(to: output, atomically: true, encoding: .utf8)
            }
            exit(EXIT_SUCCESS)
        } catch {
            FileHandle.standardError.write(Data("\n\(Self.errorPrefix)\(error.localizedDescription)\n".utf8))
            exit(EXIT_FAILURE)
        }
    }

    @MainActor
    private func convert(_ input: URL, to format: FileFormat) throws {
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
            let output = output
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
