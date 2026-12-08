import Foundation

// Entirely intercepted transport: no BMW account, real VIN or network needed.
final class CacheCheckProtocol: URLProtocol {
    static let lock = NSLock()
    static var requests: [URLRequest] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.lock()
        Self.requests.append(request)
        let number = Self.requests.count
        Self.lock.unlock()
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json", "Cache-Control": "public, max-age=3600", "Date": "Wed, 02 Dec 2026 11:00:00 GMT", "Age": "0"])!
        let body = "{\"telematicData\":{\"vehicle.drivetrain.batteryManagement.header\":{\"value\":\"\(number == 1 ? 5 : 42)\",\"unit\":\"%\",\"timestamp\":\"2026-12-02T11:00:00Z\"}}}"
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .allowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main struct NetworkPolicyChecks {
    @MainActor static func main() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CacheCheckProtocol.self]
        configuration.urlCache = URLCache(memoryCapacity: 1_000_000, diskCapacity: 0, diskPath: nil)
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let client = BMWCarDataClient(urlSession: session)
        var quotaCalls = 0
        var metadataLogged = false
        client.onRuntimeEvent = { message in
            if message.contains("HTTP-Metadaten") && message.contains("Age=0") { metadataLogged = true }
        }
        let first = try await client.fetchTelematicData(vin: "TEST_ONLY_NOT_A_VIN", containerId: "test", accessToken: "test-only", onQuotaCall: { quotaCalls += 1 })
        let second = try await client.fetchTelematicData(vin: "TEST_ONLY_NOT_A_VIN", containerId: "test", accessToken: "test-only", onQuotaCall: { quotaCalls += 1 })
        guard first[SoCResolver.sources[1]]?.doubleValue == 5,
              second[SoCResolver.sources[1]]?.doubleValue == 42,
              quotaCalls == 2, CacheCheckProtocol.requests.count == 2 else {
            fatalError("HTTP requests or changed response were lost/cached")
        }
        for request in CacheCheckProtocol.requests {
            guard request.cachePolicy == .reloadIgnoringLocalAndRemoteCacheData,
                  request.value(forHTTPHeaderField: "Cache-Control") == "no-cache, no-store, max-age=0",
                  request.value(forHTTPHeaderField: "Pragma") == "no-cache" else { fatalError("Cache bypass headers missing") }
        }
        guard metadataLogged else { fatalError("Response cache diagnostics missing") }
        let signed = try Data(contentsOf: URL(fileURLWithPath: "Config/app-config.signed.json"))
        let release = try SignedAppearanceConfig.verifiedRelease(from: signed)
        guard release.revision >= 2, release.cockpit != nil else { fatalError("Signed OTA config failed") }
        var object = try JSONSerialization.jsonObject(with: signed) as! [String: String]
        object["payload"] = Data("{}".utf8).base64EncodedString()
        do {
            _ = try SignedAppearanceConfig.verifiedRelease(from: JSONSerialization.data(withJSONObject: object))
            fatalError("Tampered OTA config accepted")
        } catch {}
        print("SIGNED OTA CHECKS PASSED: authentic config accepted and tampered payload rejected")
        print("NETWORK POLICY CHECKS PASSED: two intercepted requests, changed SoC, bypass policy, quota count, safe metadata")
    }
}
