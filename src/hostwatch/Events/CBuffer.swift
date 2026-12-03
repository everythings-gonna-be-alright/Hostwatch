import Foundation

extension String {
    /// A C string from a buffer the system filled (proc_pidpath, getnameinfo, inet_ntop, an interface name): up to its
    /// terminating NUL, as UTF-8. `String(cString:)` on an array is deprecated for this.
    init(cBuffer buf: [CChar]) {
        // Decoded straight from the buffer's bytes: mapping to [UInt8] first made a second copy on every call.
        self = buf.withUnsafeBytes { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}
