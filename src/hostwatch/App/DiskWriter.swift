import Foundation

/// Encodes and writes a store's file off the main thread, one write at a time in the order asked, so a newer
/// snapshot never lands before an older one. A recorded trace had the network map's JSON (75 ms) and Protection's
/// findings encoded on the main thread every few seconds, holding up whatever the window was doing.
enum DiskWriter {
    private static let queue = DispatchQueue(label: "hostwatch.disk-writer", qos: .utility)

    /// `sync`: at quit, written before returning (after anything still queued).
    static func write(sync: Bool = false, _ work: @escaping @Sendable () -> Void) {
        if sync { queue.sync(execute: work) } else { queue.async(execute: work) }
    }
}
