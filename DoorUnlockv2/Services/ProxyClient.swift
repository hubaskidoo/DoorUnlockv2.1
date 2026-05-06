import Foundation

// MARK: - Models

struct UnlockRequest: Codable {
    let user_id: String
    let door_id: String
}

struct UnlockResponse: Codable {
    let status: String
}

enum UnlockResult {
    case success
    case rateLimited
    case serviceUnavailable(String)
    case accessDenied(String)
    case networkError(Error)
}

// MARK: - Proxy Client

final class ProxyClient: ObservableObject {

    static let shared = ProxyClient()

    @Published var isLinked: Bool? = nil   // nil = checking, true = ok, false = unreachable

    private let baseURL: URL
    private let bearerToken: String
    private let userId: String
    private let session: URLSession
    private let log = AppLogger.shared

    private init() {
        let config = ProxyClient.loadConfig()
        guard let url = URL(string: config.baseURL) else {
            fatalError("Invalid proxyBaseURL in ProxyConfig.plist: \(config.baseURL)")
        }
        self.baseURL     = url
        self.bearerToken = config.bearerToken
        self.userId      = config.userId

        let sessionConfig = URLSessionConfiguration.default
        sessionConfig.timeoutIntervalForRequest  = 5
        sessionConfig.timeoutIntervalForResource = 10
      
        // Load mTLS client identity from P12 bundle if configured.
        // For test builds without mTLS, leave clientCertP12 empty in ProxyConfig.plist.
        let identity = config.clientCertP12.isEmpty
            ? nil
            : ProxyClient.loadIdentity(p12Name: config.clientCertP12,
                                       password: config.clientCertPassword)

        self.session = URLSession(configuration: sessionConfig,
                                  delegate: TLSDelegate(identity: identity),
                                  delegateQueue: nil)

        log.info("ProxyClient init — endpoint: \(config.baseURL) userId: \(config.userId)")
        if identity != nil {
            log.info("mTLS identity loaded from \(config.clientCertP12).p12")
        } else {
            log.warn("No mTLS client cert configured — TEST MODE")
        }

      //  Task { await verifyConnection() }
    }

    // MARK: - Health check

    func verifyConnection() async {
        let endpoint = baseURL.appendingPathComponent("health/")
        log.info("LINK checking proxy reachability → \(endpoint.absoluteString)")

        var request = URLRequest(url: endpoint)
        request.httpMethod = "GET"
        if !bearerToken.isEmpty {
            request.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
        }

        do {
            let (_, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                log.info("LINK ✓ proxy linked — endpoint=\(baseURL.absoluteString) userId=\(userId) HTTP=\(http.statusCode)")
                await MainActor.run { isLinked = true }
            } else {
                let code = (response as? HTTPURLResponse)?.statusCode ?? -1
                log.warn("LINK proxy responded but with unexpected status HTTP=\(code)")
                await MainActor.run { isLinked = false }
            }
        } catch {
            log.error("LINK ✗ proxy unreachable — \(error.localizedDescription)")
            await MainActor.run { isLinked = false }
        }
    }

    // MARK: - Unlock

    func unlock(doorId: String) async -> UnlockResult {
        let endpoint = baseURL.appendingPathComponent("unlock/")
        log.info("SEND unlock doorId=\(doorId) userId=\(userId) → \(endpoint.absoluteString)")

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !bearerToken.isEmpty {
            request.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
            log.info("Authorization header added")
        }

        do {
            request.httpBody = try JSONEncoder().encode(
                UnlockRequest(user_id: userId, door_id: doorId)
            )
        } catch {
            log.error("JSON encode failed: \(error)")
            return .networkError(error)
        }

        do {
            let (data, response) = try await session.data(for: request)

            guard let http = response as? HTTPURLResponse else {
                log.error("Non-HTTP response received")
                return .networkError(URLError(.badServerResponse))
            }

            let body = String(data: data, encoding: .utf8) ?? "<empty>"
            log.info("RESPONSE HTTP \(http.statusCode) body=\(body)")

            let reason = (try? JSONDecoder().decode(UnlockResponse.self, from: data))?.status ?? "unknown"

            switch http.statusCode {
            case 200:
                log.info("RESULT success doorId=\(doorId)")
                return .success
            case 429:
                log.warn("RESULT rate_limited doorId=\(doorId)")
                return .rateLimited
            case 503:
                log.warn("RESULT service_unavailable reason=\(reason)")
                return .serviceUnavailable(reason)
            case 401, 403:
                log.warn("RESULT access_denied HTTP=\(http.statusCode) reason=\(reason)")
                return .accessDenied(reason)
            default:
                log.warn("RESULT unexpected HTTP=\(http.statusCode) reason=\(reason)")
                return .serviceUnavailable("http_\(http.statusCode)")
            }

        } catch let e as URLError where e.code == .timedOut {
            log.error("TIMEOUT doorId=\(doorId)")
            return .serviceUnavailable("request_timeout")
        } catch {
            log.error("NETWORK ERROR doorId=\(doorId) — \(error.localizedDescription)")
            return .networkError(error)
        }
    }

    // MARK: - Config

    private struct Config {
        let baseURL: String
        let bearerToken: String
        let userId: String
        let clientCertP12: String      // filename without extension, e.g. "client"
        let clientCertPassword: String // P12 export password
    }

    private static func loadConfig() -> Config {
        guard
            let path = Bundle.main.path(forResource: "ProxyConfig", ofType: "plist"),
            let dict = NSDictionary(contentsOfFile: path) as? [String: String]
        else {
            AppLogger.shared.warn("ProxyConfig.plist not found — using hardcoded defaults")
            return Config(
                baseURL:            "https://cloudcity.csumb.edu:8443",
                bearerToken:        "",
                userId:             "test-user",
                clientCertP12:      "",
                clientCertPassword: ""
            )
        }
        return Config(
            baseURL:            dict["proxyBaseURL"]         ?? "https://cloudcity.csumb.edu:8443",
            bearerToken:        dict["bearerToken"]          ?? "",
            userId:             dict["userId"]               ?? "test-user",
            clientCertP12:      dict["clientCertP12"]        ?? "",
            clientCertPassword: dict["clientCertPassword"]   ?? ""
        )
    }

    // MARK: - Identity loader

    /// Loads a PKCS#12 identity from the app bundle.
    /// The P12 file must be added to the Xcode target (drag into project, check target membership).
    /// In ProxyConfig.plist set clientCertP12 to the filename WITHOUT the .p12 extension.
    ///
    /// For the current test build this can be left empty — the TLSDelegate will
    /// accept the server's self-signed cert and skip client cert presentation.
    private static func loadIdentity(p12Name: String, password: String) -> SecIdentity? {
        guard
            let url  = Bundle.main.url(forResource: p12Name, withExtension: "p12"),
            let data = try? Data(contentsOf: url)
        else {
            AppLogger.shared.error("mTLS: P12 file '\(p12Name).p12' not found in bundle")
            return nil
        }
        AppLogger.shared.info("mTLS: p12 URL = \(url.path)")
        AppLogger.shared.info("mTLS: p12 data size = \(data.count) bytes")
        let options: [String: Any] = [kSecImportExportPassphrase as String: password]
        var items: CFArray?
        let status = SecPKCS12Import(data as CFData, options as CFDictionary, &items)

        guard status == errSecSuccess,
              let array = items as? [[String: Any]],
              let first = array.first,
              let identityRef = first[kSecImportItemIdentity as String]
        else {
            AppLogger.shared.error("mTLS: Failed to import P12 '\(p12Name)' — status=\(status)")
            return nil
        }
        let identity = identityRef as! SecIdentity

        AppLogger.shared.info("mTLS: identity loaded from \(p12Name).p12")
        return identity
    }
}

// MARK: - TLS Delegate
// Handles both server trust validation and mTLS client cert presentation.
//
// Server trust: currently accepts self-signed certs (TEST MODE).
//   When ca.crt is installed on the iPhone as a trusted root and the proxy
//   uses a CA-signed cert, remove the useCredential override and callftimeout
//   completionHandler(.performDefaultHandling, nil) instead.
//
// Client cert: presents the loaded P12 identity when the proxy requests it.
//   If no identity is loaded (empty clientCertP12 in plist), the challenge
//   is cancelled — the proxy must have ClientCertificateRequired = false
//   for test builds without a client cert.

 class TLSDelegate: NSObject, URLSessionDelegate, URLSessionTaskDelegate {

    private let identity: SecIdentity?

    init(identity: SecIdentity?) {
        self.identity = identity
    }

    // Session-level — handles server trust (connection-level challenge)
    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        handleChallenge(challenge, completionHandler: completionHandler)
    }

    // Task-level — handles client cert challenge when using async/await data(for:)
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        handleChallenge(challenge, completionHandler: completionHandler)
    }

    private func handleChallenge(
        _ challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        switch challenge.protectionSpace.authenticationMethod {

        case NSURLAuthenticationMethodServerTrust:
            AppLogger.shared.info("TLS server trust challenge — using default handling (CA trusted)")
            completionHandler(.performDefaultHandling, nil)

        case NSURLAuthenticationMethodClientCertificate:
            AppLogger.shared.info("mTLS: client cert challenge received — identity=\(identity != nil ? "loaded" : "NIL")")
            guard let identity else {
                AppLogger.shared.warn("mTLS client cert challenge — no identity loaded, cancelling")
                completionHandler(.cancelAuthenticationChallenge, nil)
                return
            }
            AppLogger.shared.info("mTLS: responding to client cert challenge")
            let credential = URLCredential(
                identity:     identity,
                certificates: nil,
                persistence:  .forSession
            )
            completionHandler(.useCredential, credential)

        default:
            AppLogger.shared.info("TLS challenge: \(challenge.protectionSpace.authenticationMethod) — default handling")
            completionHandler(.performDefaultHandling, nil)
        }
    }
}

