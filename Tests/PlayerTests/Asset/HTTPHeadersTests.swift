import XCTest
@testable import PillarboxPlayer

/// 验证媒体项的请求配置隔离，避免复用同一 URL 时沿用旧来源头。
final class HTTPHeadersTests: XCTestCase {
    /// 同地址同配置可以相等，不同来源及无来源必须视为不同资源。
    func testResourceIdentityIncludesHeaders() {
        let url = URL(string: "https://example.com/video.m3u8")!
        let first = Asset.simple(url: url, headers: ["Referer": "https://first.example/"])
        let same = Asset.simple(url: url, headers: ["Referer": "https://first.example/"])
        let other = Asset.simple(url: url, headers: ["Referer": "https://other.example/"])
        let plain = Asset.simple(url: url)
        XCTAssertEqual(first.resource, same.resource)
        XCTAssertNotEqual(first.resource, other.resource)
        XCTAssertNotEqual(first.resource, plain.resource)
        XCTAssertEqual(plain.resource, Asset.simple(url: url, headers: [:]).resource)
    }
}
