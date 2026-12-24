import Foundation
import ZIPFoundation

struct ZIPProgress: Sendable {
    let verifying: Bool
    let done: Int64
    let total: Int64
}

enum ZIPService {
    private static let chunk = 128 * 1024
    typealias Report = (ZIPProgress) -> Void

    // Call on a worker. The writer must close before a fresh reader is opened.
    static func build(_ plan: ZIPPlan, at url: URL, report: Report = { _ in }) throws {
        let parent = url.deletingLastPathComponent()
        let values = try parent.resourceValues(forKeys: [.volumeAvailableCapacityKey])
        guard let capacity = values.volumeAvailableCapacity else { throw ZIPFailure.space }
        try plan.checkSpace(Int64(capacity))
        try write(plan, to: url, report: report)
        try Task.checkCancellation()
        try verify(plan, at: url, report: report)
        for entry in plan.entries {
            try Task.checkCancellation()
            try entry.validate()
        }
    }

    private static func write(_ plan: ZIPPlan, to url: URL, report: Report) throws {
        let writer = try Archive(url: url, accessMode: .create)
        var done: Int64 = 0
        for item in plan.entries {
            try Task.checkCancellation()
            try item.validate()
            try autoreleasepool {
                let handle = try item.directory ? nil : item.openFile()
                defer { try? handle?.close() }
                try writer.addEntry(
                    with: item.path, type: item.directory ? .directory : .file,
                    uncompressedSize: item.bytes,
                    modificationDate: Date(timeIntervalSince1970: Double(item.stamp.modified)),
                    compressionMethod: item.bytes == 0 ? .none : .deflate, bufferSize: chunk
                ) { offset, count in
                    try Task.checkCancellation()
                    guard count > 0, let handle else { return Data() }
                    var data = Data(count: count)
                    let n = data.withUnsafeMutableBytes {
                        pread(handle.fileDescriptor, $0.baseAddress, count, offset)
                    }
                    guard n == count else { throw ZIPFailure.changed(item.path) }
                    done += Int64(data.count)
                    report(ZIPProgress(verifying: false, done: done, total: plan.bytes))
                    return data
                }
            }
            try item.validate()
        }
    }

    static func verify(_ plan: ZIPPlan, at url: URL, report: Report = { _ in }) throws {
        do {
            let reader = try Archive(url: url, accessMode: .read)
            var index = 0
            var done: Int64 = 0
            report(ZIPProgress(verifying: true, done: 0, total: plan.bytes))
            for entry in reader {
                try Task.checkCancellation()
                guard index < plan.entries.count else { throw ZIPFailure.integrity }
                let expected = plan.entries[index]
                guard entry.path == expected.path, entry.uncompressedSize == UInt64(expected.bytes),
                      entry.type == (expected.directory ? .directory : .file) else { throw ZIPFailure.integrity }
                var length: Int64 = 0
                let crc = try reader.extract(entry, bufferSize: chunk) { data in
                    try Task.checkCancellation()
                    length += Int64(data.count)
                    guard length <= expected.bytes else { throw ZIPFailure.integrity }
                    done += Int64(data.count)
                    report(ZIPProgress(verifying: true, done: done, total: plan.bytes))
                }
                guard length == expected.bytes, crc == entry.checksum else { throw ZIPFailure.integrity }
                index += 1
            }
            guard index == plan.entries.count else { throw ZIPFailure.integrity }
        } catch is CancellationError { throw CancellationError() }
        catch { throw ZIPFailure.integrity }
    }

    static func contents(at url: URL) throws -> [String] {
        try Archive(url: url, accessMode: .read).map { $0.path }
    }
}
