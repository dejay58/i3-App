import Foundation

struct CrashBreadcrumb: Codable, Equatable {
    let date: Date
    let stage: String
}
struct CrashDebugReport: Codable {
    let id: UUID
    let receivedAt: Date
    let diagnosticJSON: String
}
struct CrashDebugData: Codable {
    let breadcrumbs: [CrashBreadcrumb]
    let reports: [CrashDebugReport]
}

/// Strict structural filter: no exception messages, paths, userInfo or credentials.
/// UUIDs and numeric instruction offsets are sufficient for dSYM symbolication.
enum CrashDiagnosticSanitizer {
    static let containers: Set<String> = ["crashDiagnostics", "hangDiagnostics", "cpuExceptionDiagnostics", "diskWriteExceptionDiagnostics", "diagnosticMetaData", "callStackTree", "callStacks", "callStackRootFrames", "subFrames", "frames", "threads"]
    static let numbers: Set<String> = ["address", "offsetIntoBinary", "sampleCount", "threadId", "threadAttributed", "exceptionType", "exceptionCode", "signal", "cpuArchitecture", "cpuSubtype", "isCallStackPerThread"]
    static let versions: Set<String> = ["appBuildVersion", "appVersion", "appShortVersion", "version"]
    static func sanitize(_ data: Data) -> String? {
        guard data.count <= 4_000_000, let root = try? JSONSerialization.jsonObject(with: data) else { return nil }
        var budget = 1400
        func clean(_ value: Any, depth: Int) -> Any? {
            guard depth < 40, budget > 0 else { return nil }
            budget -= 1
            if let array = value as? [Any] { return Array(array.prefix(128)).compactMap { clean($0, depth: depth + 1) } }
            guard let dictionary = value as? [String: Any] else { return nil }
            var output: [String: Any] = [:]
            for key in dictionary.keys.sorted() {
                let item = dictionary[key]!
                if containers.contains(key), let filtered = clean(item, depth: depth + 1) { output[key] = filtered }
                else if numbers.contains(key), let number = item as? NSNumber { output[key] = number }
                else if key == "binaryUUID", let text = item as? String, UUID(uuidString: text) != nil { output[key] = text }
                else if versions.contains(key), let text = item as? String,
                        text.range(of: "^[0-9.]{1,40}$", options: .regularExpression) != nil { output[key] = text }
            }
            return output
        }
        guard let filtered = clean(root, depth: 0) as? [String: Any], !filtered.isEmpty,
              let encoded = try? JSONSerialization.data(withJSONObject: filtered, options: [.sortedKeys]), encoded.count <= 48_000 else { return nil }
        return String(data: encoded, encoding: .utf8)
    }
}
