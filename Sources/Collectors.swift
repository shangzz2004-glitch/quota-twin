import Foundation
import Security
import LocalAuthentication

enum Locations {
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let runtime = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("local.ai.quotabar", isDirectory: true)
    static let cache = runtime.appendingPathComponent("quotas.json")
    static let installed = home.appendingPathComponent("Applications/QuotaTwin.app")
}

private final class SameEndpoint: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum Collectors {
    private static let session = makeSession(resourceTimeout: 12)
    private static let subscriptionSession = makeSession(resourceTimeout: 5)
    private static func makeSession(resourceTimeout: TimeInterval) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = resourceTimeout
        return URLSession(configuration: config, delegate: SameEndpoint(), delegateQueue: nil)
    }
    private static func get(_ url: String, token: String, headers: [String:String] = [:], session: URLSession = session) async throws -> Data {
        var request = URLRequest(url: URL(string: url)!)
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("AIQuotaBar/1.0 (macOS)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        let (data, response) = try await session.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: return data
        case 401: throw ReadError.signedOut
        default: throw ReadError.unavailable
        }
    }
    static func customGateway(_ values: [String?]) -> Bool {
        values.compactMap { $0 }.contains { raw in
            let base = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !base.isEmpty else { return false }
            let url = URL(string: base)
            return url?.scheme?.lowercased() != "https" || url?.host?.lowercased() != "api.anthropic.com"
        }
    }
    private static func file(_ relative: String) throws -> Parser.Object? {
        let url = Locations.home.appendingPathComponent(relative)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Parser.object(Data(contentsOf: url))
    }
    private static func claudeCredentials() throws -> Parser.Object? {
        if let entry = try file(".claude/.credentials.json")?["claudeAiOauth"] as? Parser.Object { return entry }
        let context = LAContext()
        context.interactionNotAllowed = true
        let query: [CFString:Any] = [kSecClass:kSecClassGenericPassword, kSecAttrService:"Claude Code-credentials",
                                    kSecReturnData:true, kSecMatchLimit:kSecMatchLimitOne, kSecUseAuthenticationContext:context]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw ReadError.unavailable }
        return try Parser.object(data)["claudeAiOauth"] as? Parser.Object
    }
    static func fetch(_ id: Provider, manual: Bool) async throws -> Reading {
        switch id {
        case .antigravity:
            return try await NativeUsage.fetch()
        case .codex:
            let tokens = try file(".codex/auth.json")?["tokens"] as? Parser.Object
            guard let token = tokens?["access_token"] as? String, !token.isEmpty else { throw ReadError.signedOut }
            let accountId = tokens?["account_id"] as? String
            let headers = accountId.map { ["ChatGPT-Account-Id": $0] } ?? [:]
            async let account = try? get("https://chatgpt.com/backend-api/accounts/check/v4-2023-04-27",
                                         token: token, headers: headers, session: subscriptionSession)
            let data = try await get("https://chatgpt.com/backend-api/wham/usage", token: token, headers: headers)
            var reading = try Parser.codex(data)
            if let details = await account {
                reading.subscriptionEndsAt = Parser.codexSubscriptionEnd(details, accountId: accountId)
            }
            return reading
        case .claude:
            let env = ProcessInfo.processInfo.environment
            let settings = try file(".claude/settings.json")?["env"] as? Parser.Object
            if customGateway([env["ANTHROPIC_BASE_URL"], settings?["ANTHROPIC_BASE_URL"] as? String]) {
                return Reading(state: .gateway)
            }
            let oauth: Parser.Object?
            if let token = env["CLAUDE_CODE_OAUTH_TOKEN"], !token.isEmpty { oauth = ["accessToken":token] }
            else { oauth = try claudeCredentials() }
            guard let token = oauth?["accessToken"] as? String, !token.isEmpty else { throw ReadError.signedOut }
            let data = try await get("https://api.anthropic.com/api/oauth/usage", token: token,
                                     headers: ["anthropic-beta":"oauth-2025-04-20"])
            return try Parser.claude(data, plan: oauth?["subscriptionType"] as? String)
        }
    }
}
