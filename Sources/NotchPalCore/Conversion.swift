import Foundation

public enum FileFormat: String, CaseIterable, Sendable, Identifiable {
    case png, jpg, heic, tiff, gif
    case pdf, docx, rtf, odt, html, txt
    case m4a, wav, aiff, flac
    case mp4, mov

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .docx: return "Word (.docx)"
        case .odt: return "OpenDocument (.odt)"
        case .txt: return "Plain text (.txt)"
        case .rtf: return "Rich text (.rtf)"
        default: return rawValue.uppercased()
        }
    }
}

public enum FileKind: Equatable, Sendable {
    case image, pdf, document, pagesDocument, spreadsheet, presentation, audio, video

    public init?(fileExtension: String) {
        switch fileExtension.lowercased() {
        case "png", "jpg", "jpeg", "heic", "heif", "tif", "tiff", "gif", "bmp", "webp", "avif", "ico", "psd":
            self = .image
        case "pdf": self = .pdf
        case "docx", "doc", "rtf", "odt", "html", "htm", "txt", "text", "md", "markdown": self = .document
        case "pages": self = .pagesDocument
        case "xlsx", "xls", "ods", "numbers": self = .spreadsheet
        case "pptx", "ppt", "odp", "key": self = .presentation
        case "mp3", "m4a", "aac", "wav", "aif", "aiff", "caf", "flac": self = .audio
        case "mp4", "mov", "m4v": self = .video
        default: return nil
        }
    }
}

/// Installed apps that render office documents faithfully.
public enum OfficeApp: Hashable, Sendable, CaseIterable {
    case libreOffice, pages, numbers, keynote

    /// Several identifiers because Apple has shipped these apps under more than one.
    public var bundleIdentifiers: [String] {
        switch self {
        case .libreOffice: return ["org.libreoffice.script", "org.libreoffice.LibreOffice"]
        case .pages: return ["com.apple.iWork.Pages", "com.apple.Pages"]
        case .numbers: return ["com.apple.iWork.Numbers", "com.apple.Numbers"]
        case .keynote: return ["com.apple.iWork.Keynote", "com.apple.Keynote"]
        }
    }
}

public enum ConversionCatalog {
    /// Formats a file can be converted to, given the office apps installed.
    public static func targets(fileExtension: String, apps: Set<OfficeApp>) -> [FileFormat] {
        guard let kind = FileKind(fileExtension: fileExtension) else { return [] }
        let all: [FileFormat]
        switch kind {
        case .image: all = [.png, .jpg, .heic, .tiff, .gif, .pdf]
        case .pdf: all = [.png, .jpg, .txt]
        case .document: all = [.pdf, .docx, .rtf, .odt, .html, .txt]
        case .audio: all = [.m4a, .wav, .aiff, .flac]
        case .video: all = [.mp4, .mov, .m4a]
        case .pagesDocument, .spreadsheet, .presentation:
            all = officeApps(fileExtension: fileExtension, apps: apps).isEmpty ? [] : [.pdf]
        }
        let own = canonical(fileExtension)
        return all.filter { $0.rawValue != own }
    }

    /// Formats that every one of the given files can be converted to.
    public static func commonTargets(fileExtensions: [String], apps: Set<OfficeApp>) -> [FileFormat] {
        guard let first = fileExtensions.first else { return [] }
        var result = targets(fileExtension: first, apps: apps)
        for ext in fileExtensions.dropFirst() {
            let other = targets(fileExtension: ext, apps: apps)
            result.removeAll { !other.contains($0) }
        }
        return result
    }

    /// Office apps to try for a PDF export, best first. LibreOffice leads
    /// because it runs without showing a window or asking for permission.
    public static func officeApps(fileExtension: String, apps: Set<OfficeApp>) -> [OfficeApp] {
        let ext = fileExtension.lowercased()
        let candidates: [OfficeApp]
        switch FileKind(fileExtension: ext) {
        case .document:
            candidates = ["docx", "doc", "rtf"].contains(ext) ? [.libreOffice, .pages]
                : ext == "odt" ? [.libreOffice] : []
        case .pagesDocument: candidates = [.pages]
        case .spreadsheet: candidates = ext == "numbers" ? [.numbers] : ext == "ods" ? [.libreOffice] : [.libreOffice, .numbers]
        case .presentation: candidates = ext == "key" ? [.keynote] : ext == "odp" ? [.libreOffice] : [.libreOffice, .keynote]
        default: candidates = []
        }
        return candidates.filter(apps.contains)
    }

    static func canonical(_ ext: String) -> String {
        switch ext.lowercased() {
        case "jpeg": return "jpg"
        case "tif": return "tiff"
        case "aif": return "aiff"
        case "htm": return "html"
        case "text": return "txt"
        case let other: return other
        }
    }
}

public struct ToolCommand: Equatable, Sendable {
    public var executable: String
    public var arguments: [String]

    /// For messages.
    public var name: String

    public init(executable: String, arguments: [String]) {
        self.executable = executable
        self.arguments = arguments
        name = URL(fileURLWithPath: executable).lastPathComponent
    }

    /// The same command without network access, so that a document cannot report
    /// back that it was opened, and without write access to anything but
    /// temporary folders. sandbox-exec is marked as deprecated, but there is no
    /// other way to confine a tool that is not one's own.
    public func sandboxed(writingTo directory: URL) -> ToolCommand {
        let profile = """
        (version 1)
        (allow default)
        (deny network* (remote ip) (local ip))
        (deny network-outbound (literal "/private/var/run/mDNSResponder"))
        (deny appleevent-send)
        (deny file-write*)
        (allow file-write* (subpath (param "OUTPUT")) (subpath "/private/var/folders") (subpath "/dev"))
        ; LibreOffice puts a lock there and first checks that it can.
        (allow file-write* (literal "/private/tmp") (regex #"^/private/tmp/OSL_PIPE_"))
        """
        var command = ToolCommand(
            executable: "/usr/bin/sandbox-exec",
            arguments: ["-p", profile, "-D", "OUTPUT=\(Self.realPath(directory))", executable] + arguments)
        command.name = name
        return command
    }

    /// The sandbox compares paths after following all links, including /var.
    private static func realPath(_ url: URL) -> String {
        guard let path = realpath(url.path, nil) else { return url.path }
        defer { free(path) }
        return String(cString: path)
    }

    public static func textutil(input: URL, output: URL, to format: FileFormat) -> ToolCommand {
        var arguments = ["-convert", format.rawValue, "-output", output.path]
        if ["txt", "text", "md", "markdown"].contains(input.pathExtension.lowercased()) {
            arguments += ["-format", "txt", "-inputencoding", "UTF-8"]
        }
        if format == .txt || format == .html { arguments += ["-encoding", "UTF-8"] }
        // "--" is not supported by textutil, but paths are absolute so cannot look like options.
        return ToolCommand(executable: "/usr/bin/textutil", arguments: arguments + [input.path])
    }

    public static func afconvert(input: URL, output: URL, to format: FileFormat) -> ToolCommand? {
        let encoding: [String]
        switch format {
        case .m4a: encoding = ["-f", "m4af", "-d", "aac", "-b", "256000"]
        case .wav: encoding = ["-f", "WAVE", "-d", "LEI16"]
        case .aiff: encoding = ["-f", "AIFF", "-d", "BEI16"]
        case .flac: encoding = ["-f", "flac", "-d", "flac"]
        default: return nil
        }
        return ToolCommand(executable: "/usr/bin/afconvert", arguments: encoding + [input.path, output.path])
    }

    /// Writes `<input name>.pdf` into `directory`. The private profile lets it
    /// run even while the user has LibreOffice open.
    public static func libreOffice(executable: String, input: URL, directory: URL, profile: URL) -> ToolCommand {
        ToolCommand(executable: executable, arguments: [
            "-env:UserInstallation=\(profile.absoluteString)", "--headless", "--norestore",
            "--convert-to", "pdf", "--outdir", directory.path, input.path,
        ])
    }

    /// Exports through Pages, Numbers or Keynote. Paths are passed as script
    /// arguments, never spliced into the source.
    public static func iWork(bundleIdentifier: String, input: URL, output: URL) -> ToolCommand {
        let script = """
        on run argv
            set inFile to POSIX file (item 1 of argv)
            set outFile to POSIX file (item 2 of argv)
            set wasRunning to running of application id "\(bundleIdentifier)"
            tell application id "\(bundleIdentifier)"
                set theDocument to open inFile
                try
                    export theDocument to outFile as PDF
                    close theDocument saving no
                on error message number code
                    close theDocument saving no
                    error message number code
                end try
                if not wasRunning then quit
            end tell
        end run
        """
        return ToolCommand(executable: "/usr/bin/osascript", arguments: ["-e", script, input.path, output.path])
    }
}

public enum FileNaming {
    /// Finder-style name that does not collide: "Report.pdf", "Report 2.pdf", …
    public static func available(name: String, fileExtension: String, in directory: URL,
                                 exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) -> URL {
        func url(_ stem: String) -> URL {
            let base = directory.appendingPathComponent(stem)
            return fileExtension.isEmpty ? base : base.appendingPathExtension(fileExtension)
        }
        var candidate = url(name)
        var index = 2
        while exists(candidate) {
            candidate = url("\(name) \(index)")
            index += 1
        }
        return candidate
    }

    /// Moves or copies into `directory` without ever replacing an existing file.
    @discardableResult
    public static func place(_ source: URL, in directory: URL, move: Bool) throws -> URL {
        if move && source.deletingLastPathComponent().standardizedFileURL.path == directory.standardizedFileURL.path {
            return source
        }
        let ext = source.pathExtension
        let name = ext.isEmpty ? source.lastPathComponent : source.deletingPathExtension().lastPathComponent
        let destination = available(name: name, fileExtension: ext, in: directory)
        if move {
            try FileManager.default.moveItem(at: source, to: destination)
        } else {
            try FileManager.default.copyItem(at: source, to: destination)
        }
        return destination
    }
}
