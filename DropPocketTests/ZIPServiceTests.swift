import Foundation
import XCTest
@testable import DropPocket

final class ZIPServiceTests: XCTestCase {
    private func fixture() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        return url
    }

    private func input(_ url: URL) throws -> ZIPInput {
        ZIPInput(id: UUID(), file: try XCTUnwrap(FileReference(url)))
    }

    func testPathsHiddenLinksOverlapAndUnicode() throws {
        let root = try fixture()
        let folder = root.appendingPathComponent("旅行")
        let child = folder.appendingPathComponent("Résumé.txt")
        let nested = folder.appendingPathComponent("Nested")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try Data("notes".utf8).write(to: child)
        try Data().write(to: nested.appendingPathComponent("empty"))
        try Data().write(to: folder.appendingPathComponent(".secret"))
        try Data().write(to: folder.appendingPathComponent(".DS_Store"))
        let link = folder.appendingPathComponent("outside")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: root)
        let a = root.appendingPathComponent("Report.pdf")
        let b = try fixture().appendingPathComponent("Report.pdf")
        try Data([1]).write(to: a)
        try Data([2]).write(to: b)
        let inputs = try [child, folder, a, b].map(input)
        let plan = try ZIPPlan.inspect(inputs)
        XCTAssertEqual(plan.notes.count, 5)
        let archive = root.appendingPathComponent("Output.zip")
        try ZIPService.build(plan, at: archive)
        XCTAssertEqual(try ZIPService.contents(at: archive),
                       ["旅行/", "旅行/Nested/", "旅行/Nested/empty", "旅行/Résumé.txt", "Report.pdf", "Report (2).pdf"])
        let hidden = try ZIPPlan.inspect(inputs, includeHidden: true)
        XCTAssertTrue(hidden.entries.contains { $0.path == "旅行/.secret" })
        XCTAssertFalse(hidden.entries.contains { $0.path.hasSuffix(".DS_Store") })
        XCTAssertThrowsError(try ZIPPlan.inspect([input(link)]))
    }

    func testChangedSourceMissingSourceSpaceAndCorruptOutput() throws {
        let dir = try fixture()
        let file = dir.appendingPathComponent("first.bin")
        try Data(repeating: 24, count: 524288).write(to: file)
        let plan = try ZIPPlan.inspect([input(file)])
        XCTAssertThrowsError(try plan.checkSpace(1))
        let zip = dir.appendingPathComponent(plan.name)
        try ZIPService.build(plan, at: zip)
        var bytes = try Data(contentsOf: zip)
        bytes[30 + "first.bin".utf8.count + 2] ^= 0x40
        try bytes.write(to: zip)
        XCTAssertThrowsError(try ZIPService.verify(plan, at: zip))
        try Data("invalid".utf8).write(to: zip)
        XCTAssertThrowsError(try ZIPService.verify(plan, at: zip))
        let changed = dir.appendingPathComponent("Changed.zip")
        var replaced = false
        XCTAssertThrowsError(try ZIPService.build(plan, at: changed) { _ in
            if !replaced {
                replaced = true
                try? Data("new".utf8).write(to: file, options: .atomic)
            }
        })
        XCTAssertTrue(replaced)
        try FileManager.default.removeItem(at: file)
        XCTAssertThrowsError(try ZIPService.build(plan, at: dir.appendingPathComponent("Missing.zip")))
    }

    func testStreaming() async throws {
        let dir = try fixture()
        let source = dir.appendingPathComponent("Batch")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: false)
        let profile = ProcessInfo.processInfo.environment["ZIP_PROFILE"]
        let count = profile == "tiny" ? 2000 : 1
        let size = profile == "large" ? 256 * 1024 * 1024 : (count == 1 ? 1024 * 1024 : 512)
        for index in 0..<count {
            let url = source.appendingPathComponent("\(index).bin")
            try Data(repeating: 65, count: min(size, 1024)).write(to: url)
            let handle = try FileHandle(forWritingTo: url)
            try handle.truncate(atOffset: UInt64(size))
            try handle.close()
        }
        let file = try input(source)
        var baseline = rusage()
        getrusage(RUSAGE_SELF, &baseline)
        print("ZIP baseline RSS \(baseline.ru_maxrss)")
        let start = ContinuousClock.now
        let plan = try ZIPPlan.inspect([file])
        XCTAssertEqual(plan.bytes, Int64(count * size))
        let output = dir.appendingPathComponent(plan.name)
        try ZIPService.build(plan, at: output)
        let elapsed = start.duration(to: .now)
        let latency = try await Task.detached {
            var cancelled: ContinuousClock.Instant?
            do {
                try ZIPService.build(plan, at: dir.appendingPathComponent("Cancel.zip")) { progress in
                    if cancelled == nil && progress.done >= progress.total / 3 {
                        cancelled = .now
                        withUnsafeCurrentTask { $0?.cancel() }
                    }
                }
                throw ZIPFailure.integrity
            } catch is CancellationError {
                return try XCTUnwrap(cancelled).duration(to: .now)
            }
        }.value
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        print("ZIP profile \(count) x \(size) bytes, verified in \(elapsed), peak RSS \(usage.ru_maxrss), cancel \(latency)")
    }
}
