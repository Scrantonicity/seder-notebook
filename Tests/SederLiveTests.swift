import CryptoKit
import Foundation
import Testing
@testable import SederNotebook

private nonisolated let live = ProcessInfo.processInfo.environment

/// Reads from a platform that is really up, when the environment names one and a token for it:
/// `SEDER_LIVE=http://127.0.0.1:3000 SEDER_LIVE_TOKEN=… swift test --filter SederLiveTests`.
/// What it reads is somebody's, so a failure says what was wrong and never what came.
@Suite(.enabled(if: live["SEDER_LIVE"] != nil && live["SEDER_LIVE_TOKEN"] != nil))
struct SederLiveTests {
    @Test func aStudentsDayAndOneFileComeWhole() async throws {
        let origin = try #require(SederConnection.address(live["SEDER_LIVE"]), "the address is not one the app takes")
        let api = PenAPI(origin: origin, token: Secret(live["SEDER_LIVE_TOKEN"] ?? ""))

        let me = try await api.me(), hasCourses = !me.courses.isEmpty
        try #require(hasCourses, "no courses came")
        let today = try await api.today(), isOnTime = abs(today.now.timeIntervalSinceNow) < 120
        #expect(isOnTime, "the clocks are apart")

        var pdf: PenMaterial?, tries = 0
        for course in me.courses where pdf == nil {
            for file in try await api.material(course: course.id).items where pdf == nil && tries < 20 {
                tries += 1
                let found = try await api.material(file.id)
                if found.url != nil { pdf = found }
            }
        }
        let count = pdf?.bytes, hash = pdf?.sha256
        let link = try #require(pdf?.url, "no file with a PDF among the first twenty")
        let file = try await api.download(link)
        defer { try? FileManager.default.removeItem(at: file) }
        let bytes = try Data(contentsOf: file)
        #expect(bytes.count == count)
        #expect(SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined() == hash)
        let isPDF = bytes.starts(with: Data("%PDF".utf8))
        #expect(isPDF, "the bytes are not a PDF")
    }
}
