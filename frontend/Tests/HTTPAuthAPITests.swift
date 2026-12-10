import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import Komanda

/// Intercepts only the test host. The real adapter still encodes requests and decodes responses.
private final class AuthFixtureProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "fixture.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let payload = jsonBody()
        let (status, json) = reply(path: url.path, payload: payload)
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(json.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    private func jsonBody() -> [String: String] {
        var data = request.httpBody ?? Data()
        if data.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096)
            while true {
                let count = stream.read(&buffer, maxLength: 4096)
                if count <= 0 { break }
                data.append(contentsOf: buffer.prefix(count))
            }
        }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }

    private func reply(path: String, payload: [String: String]) -> (Int, String) {
        let user = #"{"id":"a12","first_name":"Anna","last_name":"Ivanova","contact":{"type":"email","value":"anna@example.org"}}"#
        let session = #"{"token":"session-token","user":\#(user),"expires_at":"2027-01-15T10:00:00.123456Z"}"#
        if path == "/api/v1/auth/me" || path == "/api/v1/auth/logout" {
            guard request.value(forHTTPHeaderField: "Authorization") == "Bearer session-token" else {
                return (401, #"{"code":"unauthorized"}"#)
            }
            switch (request.httpMethod, path) {
            case ("GET", "/api/v1/auth/me"): return (200, user)
            case ("POST", "/api/v1/auth/logout") where payload.isEmpty: return (204, "")
            default: return (405, "")
            }
        }
        guard request.httpMethod == "POST",
              request.value(forHTTPHeaderField: "Content-Type") == "application/json",
              request.value(forHTTPHeaderField: "Authorization") == nil else { return (400, "{}") }
        let fields = Set(payload.keys)
        let profileKeys: Set<String> = ["first_name", "last_name", "contact"]
        switch path {
        case "/api/v1/auth/check-contact" where fields == profileKeys,
             "/api/v1/auth/register" where fields == profileKeys.union(["password"]):
            if payload["first_name"] != "Anna" || payload["last_name"] != "Ivanova" {
                return (422, #"{"code":"validation_error","fields":{"first_name":"Проверьте имя"}}"#)
            }
            if payload["contact"] == "taken@example.org" {
                return (409, #"{"code":"contact_taken","fields":{"contact":"Аккаунт с этой почтой уже существует"}}"#)
            }
            guard payload["contact"] == "anna@example.org" else { return (400, "{}") }
            if path.hasSuffix("/check-contact") {
                return (200, #"{"available":true,"contact":{"type":"email","value":"anna@example.org"}}"#)
            }
            return payload["password"] == "correct123" ? (201, session) : (422, #"{"code":"validation_error"}"#)
        case "/api/v1/auth/login" where fields == ["contact", "password"] && payload["contact"] == "anna@example.org":
            switch payload["password"] {
            case "correct123": return (200, session)
            case "empty-token": return (200, session.replacingOccurrences(of: "session-token", with: ""))
            case "bad-json": return (200, "oops")
            default: return (401, #"{"code":"invalid_credentials"}"#)
            }
        default: return (400, #"{"code":"invalid_json"}"#)
        }
    }
}

final class HTTPAuthAPITests: XCTestCase {
    private func api() -> HTTPAuthAPI {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [AuthFixtureProtocol.self]
        return HTTPAuthAPI(baseURL: URL(string: "https://fixture.invalid/api/v1"),
                           session: URLSession(configuration: config))
    }

    func testJSONContractAndBearerForProtectedRequests() async throws {
        let api = api()
        let contact = try Contact("Anna@Example.ORG")
        try await api.checkContact(firstName: "Anna", lastName: "Ivanova", contact: contact)
        let credentials = Credentials(contact: contact, password: "correct123")
        let token = try await api.register(firstName: "Anna", lastName: "Ivanova", credentials: credentials)
        let login = try await api.login(credentials)
        XCTAssertEqual(token, "session-token")
        XCTAssertEqual(login, token)
        try await api.checkSession(token: token)
        try await api.logout(token: token)
    }

    func testDuplicateCredentialsAndExpiredTokenAreDistinctErrors() async throws {
        let api = api()
        let credentials = Credentials(contact: try Contact("anna@example.org"), password: "wrong")
        let taken = Credentials(contact: try Contact("taken@example.org"), password: "correct123")
        do {
            try await api.checkContact(firstName: "Anna", lastName: "Ivanova", contact: taken.contact)
            XCTFail("Expected a conflict")
        } catch APIError.contactTaken {}
        do {
            _ = try await api.register(firstName: "Anna", lastName: "Ivanova", credentials: taken)
            XCTFail("Expected a conflict")
        } catch APIError.contactTaken {}
        do {
            _ = try await api.login(credentials)
            XCTFail("Expected a credentials error")
        } catch APIError.unauthorized {}
        do {
            try await api.checkSession(token: "expired")
            XCTFail("Expected an expired session")
        } catch APIError.unauthorized {}
    }

    func testServerFieldErrorsAndMalformedSuccessResponses() async throws {
        let api = api()
        let contact = try Contact("anna@example.org")
        do {
            _ = try await api.register(firstName: "", lastName: "Ivanova",
                                       credentials: Credentials(contact: contact, password: "correct123"))
            XCTFail("Expected field errors")
        } catch let APIError.rejected(fields) {
            XCTAssertEqual(fields["first_name"], "Проверьте имя")
        }
        for password in ["empty-token", "bad-json"] {
            do {
                _ = try await api.login(Credentials(contact: contact, password: password))
                XCTFail("Expected an invalid response")
            } catch APIError.invalidResponse {}
        }
    }

    func testServerSettingAcceptsHTTPSAndRejectsRemoteCleartextOrCredentials() {
        XCTAssertNotNil(HTTPAuthAPI.serverURL("https://team.example.org/api/v1"))
        XCTAssertNil(HTTPAuthAPI.serverURL("http://team.example.org/api/v1"))
        XCTAssertNil(HTTPAuthAPI.serverURL("https://name:password@team.example.org"))
        XCTAssertNil(HTTPAuthAPI.serverURL("api/v1"))
        XCTAssertNil(HTTPAuthAPI.serverURL(nil))
    }
}

extension HTTPAuthAPITests {
    func testAccountLifecycleWithLocalGoServer() async throws {
        guard let address = ProcessInfo.processInfo.environment["DRAFT_TEST_API_URL"] else {
            throw XCTSkip("Set DRAFT_TEST_API_URL to run against a local Draft API and test database.")
        }
        let url = try XCTUnwrap(HTTPAuthAPI.serverURL(address))
        let api = HTTPAuthAPI(baseURL: url)
        let contact = try Contact("Sprint." + UUID().uuidString + "@example.org")
        let credentials = Credentials(contact: contact, password: UUID().uuidString + "x1")

        do {
            try await api.checkContact(firstName: "", lastName: "", contact: contact)
            XCTFail("Expected a profile validation error")
        } catch let APIError.rejected(fields) {
            XCTAssertNotNil(fields["first_name"])
            XCTAssertNotNil(fields["last_name"])
        }
        try await api.checkContact(firstName: "Анна", lastName: "Иванова", contact: contact)
        let token = try await api.register(firstName: "Анна", lastName: "Иванова", credentials: credentials)
        try await api.checkSession(token: token)
        do {
            try await api.checkContact(firstName: "Анна", lastName: "Иванова", contact: contact)
            XCTFail("A registered contact must be occupied")
        } catch APIError.contactTaken {}
        do {
            _ = try await api.register(firstName: "Анна", lastName: "Иванова", credentials: credentials)
            XCTFail("The server must reject duplicate registration")
        } catch APIError.contactTaken {}
        do {
            _ = try await api.login(Credentials(contact: contact, password: "incorrect123"))
            XCTFail("The server must reject a wrong password")
        } catch APIError.unauthorized {}

        try await api.logout(token: token)
        do {
            try await api.checkSession(token: token)
            XCTFail("The server must revoke the logged-out session")
        } catch APIError.unauthorized {}
        let newToken = try await api.login(credentials)
        XCTAssertNotEqual(newToken, token)
        try await api.checkSession(token: newToken)
        try await api.logout(token: newToken)
    }
}
