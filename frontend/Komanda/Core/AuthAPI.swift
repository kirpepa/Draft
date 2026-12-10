import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct Credentials: Sendable {
    let contact: Contact
    let password: String
}

protocol AuthAPI: Sendable {
    func checkContact(firstName: String, lastName: String, contact: Contact) async throws
    func register(firstName: String, lastName: String, credentials: Credentials) async throws -> String
    func login(_ credentials: Credentials) async throws -> String
    func checkSession(token: String) async throws
    func logout(token: String) async throws
}

protocol TokenStore {
    func read() throws -> String?
    func save(_ token: String) throws
    func clear() throws
}

enum APIError: Error {
    case setup, unauthorized, contactTaken, invalidRequest, invalidResponse, unavailable
    case rejected(fields: [String: String])
}

private struct ProfileBody: Encodable {
    let first_name: String
    let last_name: String
    let contact: String
    var password: String? = nil
}

private struct LoginBody: Encodable {
    let contact: String
    let password: String
}

private struct Availability: Decodable {
    let available: Bool
    let contact: Contact
}

private struct UserReply: Decodable {
    let id: String
    let first_name: String
    let last_name: String
    let contact: Contact
}

private struct SessionReply: Decodable {
    let token: String
    let user: UserReply
    let expires_at: String
}

private struct Rejection: Decodable {
    let code: String
    let fields: [String: String]?
}

/// The adapter for the Go HTTP API. The base URL includes the version prefix (e.g. /api/v1).
struct HTTPAuthAPI: AuthAPI {
    let baseURL: URL?
    let session: URLSession

    init(baseURL: URL?, session: URLSession = HTTPAuthAPI.makeSession()) {
        self.baseURL = baseURL
        self.session = session
    }

    static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 15
        return URLSession(configuration: config)
    }

    static func serverURL(_ value: String?) -> URL? {
        guard let value, let url = URL(string: value),
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil else { return nil }
        if url.scheme?.lowercased() == "https" { return url }
        #if DEBUG
        if url.scheme == "http" && ["localhost", "127.0.0.1", "[::1]", "::1"].contains(host.lowercased()) {
            return url
        }
        #endif
        return nil
    }

    func checkContact(firstName: String, lastName: String, contact: Contact) async throws {
        let body = ProfileBody(first_name: firstName, last_name: lastName, contact: contact.value)
        let data = try await request("auth/check-contact", method: "POST", body: JSONEncoder().encode(body))
        let reply = try decode(Availability.self, from: data)
        guard reply.available, reply.contact == contact else { throw APIError.invalidResponse }
    }

    func register(firstName: String, lastName: String, credentials: Credentials) async throws -> String {
        let body = ProfileBody(first_name: firstName, last_name: lastName,
                               contact: credentials.contact.value, password: credentials.password)
        let data = try await request("auth/register", method: "POST", body: JSONEncoder().encode(body),
                                     success: 201)
        return try sessionToken(from: data)
    }

    func login(_ credentials: Credentials) async throws -> String {
        let body = LoginBody(contact: credentials.contact.value, password: credentials.password)
        let data = try await request("auth/login", method: "POST", body: JSONEncoder().encode(body))
        return try sessionToken(from: data)
    }

    func checkSession(token: String) async throws {
        let data = try await request("auth/me", method: "GET", token: token)
        _ = try decode(UserReply.self, from: data)
    }

    func logout(token: String) async throws {
        _ = try await request("auth/logout", method: "POST", token: token, success: 204)
    }

    private func sessionToken(from data: Data) throws -> String {
        let token = try decode(SessionReply.self, from: data).token
        guard !token.isEmpty, token.allSatisfy({ !$0.isWhitespace && !$0.isNewline }) else {
            throw APIError.invalidResponse
        }
        return token
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        guard let value = try? JSONDecoder().decode(type, from: data) else { throw APIError.invalidResponse }
        return value
    }

    private func request(_ path: String, method: String, body: Data? = nil,
                         token: String? = nil, success: Int = 200) async throws -> Data {
        guard let baseURL else { throw APIError.setup }
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let token {
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        switch http.statusCode {
        case success: return data
        case 200..<300: throw APIError.invalidResponse
        case 401: throw APIError.unauthorized
        case 409: throw APIError.contactTaken
        case 422:
            let rejection = try decode(Rejection.self, from: data)
            guard rejection.code == "validation_error" else { throw APIError.invalidResponse }
            throw APIError.rejected(fields: rejection.fields ?? [:])
        case 400, 413, 415: throw APIError.invalidRequest
        default: throw APIError.unavailable
        }
    }
}
