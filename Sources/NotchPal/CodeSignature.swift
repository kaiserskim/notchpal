import Foundation
import Security

enum CodeSignature {
    /// LibreOffice is found by an identifier that any app can claim, and started
    /// directly, without the checks macOS does when an app is opened. So make
    /// sure that it comes from The Document Foundation.
    static func isLibreOffice(_ app: URL) -> Bool {
        let text = #"anchor apple generic and certificate leaf[subject.OU] = "7P5S3ZLCN7""#
        var code: SecStaticCode?
        var requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess, let requirement else { return false }
        return SecStaticCodeCheckValidity(code, [], requirement) == errSecSuccess
    }
}
