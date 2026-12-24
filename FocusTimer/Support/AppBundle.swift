import Foundation
import Security

/// The two steps of an update that decide whether the user still has a
/// working app afterwards.
enum AppBundle {
    /// True for a complete app whose signature matches its contents. Ad-hoc
    /// signatures pass: this catches a damaged or wrong download, not an
    /// untrusted author.
    static func isIntact(_ app: URL) -> Bool {
        guard Bundle(url: app)?.executableURL != nil else { return false }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        return SecStaticCodeCheckValidity(code, flags, nil) == errSecSuccess
    }

    /// Puts `new` in place of `installed`. The copy is finished on the same
    /// volume first and then swapped in, so a failure at any point (full
    /// disk, no permission) leaves the installed app as it was.
    static func replace(_ installed: URL, with new: URL) throws {
        let fm = FileManager.default
        let staging = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                 appropriateFor: installed, create: true)
        defer { try? fm.removeItem(at: staging) }

        let copy = staging.appendingPathComponent(installed.lastPathComponent)
        try fm.copyItem(at: new, to: copy)
        if fm.fileExists(atPath: installed.path) {
            _ = try fm.replaceItemAt(installed, withItemAt: copy, options: .usingNewMetadataOnly)
        } else {
            try fm.moveItem(at: copy, to: installed)
        }
    }
}
