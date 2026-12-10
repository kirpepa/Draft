import XCTest
@testable import Komanda

private final class MemoryTokens: TokenStore {
    var value: String?
    func read() -> String? { value }
    func save(_ token: String) { value = token }
    func clear() { value = nil }
}

private actor FixtureAPI: AuthAPI {
    enum FailureMode { case none, offline, takenOnRegister, rejectedProfile, expired }
    var mode: FailureMode = .none
    var taken = false
    var checks = 0
    var registrations = 0
    var receivedNames: [String] = []
    var receivedContact = ""
    var delayCheck = false

    func fail(with mode: FailureMode) { self.mode = mode }
    func occupyContact() { taken = true }
    func delayAvailability() { delayCheck = true }

    func checkContact(firstName: String, lastName: String, contact: Contact) async throws {
        checks += 1
        if delayCheck { try await Task.sleep(nanoseconds: 80_000_000) }
        if mode == .offline { throw URLError(.notConnectedToInternet) }
        if taken { throw APIError.contactTaken }
    }

    func register(firstName: String, lastName: String, credentials: Credentials) async throws -> String {
        registrations += 1
        receivedNames = [firstName, lastName]
        receivedContact = credentials.contact.value
        switch mode {
        case .takenOnRegister: throw APIError.contactTaken
        case .rejectedProfile: throw APIError.rejected(fields: ["first_name": "Проверьте имя", "contact": "Введите корректную почту"])
        case .offline: throw URLError(.timedOut)
        default: return "new-session"
        }
    }

    func login(_ credentials: Credentials) async throws -> String {
        guard credentials.password == "correct123" else { throw APIError.unauthorized }
        return "login-session"
    }

    func checkSession(token: String) async throws {
        if mode == .expired { throw APIError.unauthorized }
        if mode == .offline { throw URLError(.notConnectedToInternet) }
    }

    func logout(token: String) async throws { try await checkSession(token: token) }
}

final class AuthFlowTests: XCTestCase {
    @MainActor
    private func registration(_ api: FixtureAPI, tokens: MemoryTokens = MemoryTokens()) async -> AuthFlow {
        let flow = AuthFlow(api: api, tokens: tokens)
        await flow.restore()
        flow.startRegistration()
        flow.firstName = " Анна "
        flow.lastName = "Иванова"
        flow.contact = "89991234567"
        return flow
    }

    @MainActor func testFormReportsAllIssuesAndClearsOnlyEditedField() async {
        let api = FixtureAPI()
        let flow = await registration(api)
        flow.firstName = "Иван1"
        flow.lastName = "-"
        flow.contact = "abc"
        await flow.checkContact()
        XCTAssertEqual(flow.errors.count, 3)
        flow.firstName = "Иван"
        XCTAssertNil(flow.errors[.firstName])
        XCTAssertNotNil(flow.errors[.lastName])
        XCTAssertNotNil(flow.errors[.contact])
        let requests = await api.checks
        XCTAssertEqual(requests, 0)
    }

    @MainActor func testRetryAfterNetworkErrorAndPreventDuplicateChecks() async {
        let api = FixtureAPI()
        let flow = await registration(api)
        await api.fail(with: .offline)
        await flow.checkContact()
        XCTAssertEqual(flow.screen, .registration)
        XCTAssertNotNil(flow.message)
        XCTAssertFalse(flow.busy)
        XCTAssertEqual(flow.contact, "89991234567")
        await api.fail(with: .none)
        await api.delayAvailability()
        async let first: Void = flow.checkContact()
        async let second: Void = flow.checkContact()
        _ = await (first, second)
        let count = await api.checks
        XCTAssertEqual(count, 2) // One failed request and one retry.
        XCTAssertEqual(flow.screen, .password)
    }

    @MainActor func testCheckTakenOffersLoginAndErasesRegistrationDraft() async {
        let api = FixtureAPI()
        let flow = await registration(api)
        await api.occupyContact()
        await flow.checkContact()
        XCTAssertTrue(flow.contactTaken)
        flow.startLogin()
        XCTAssertEqual(flow.screen, .login)
        XCTAssertEqual(flow.contact, "89991234567")
        XCTAssertTrue(flow.firstName.isEmpty)
        flow.back()
        XCTAssertTrue(flow.contact.isEmpty)
    }

    @MainActor func testPasswordChecksOnlyOnSubmitAndDraftSurvivesBack() async {
        let api = FixtureAPI()
        let flow = await registration(api)
        await flow.checkContact()
        flow.password = "no-digits"
        flow.confirmation = "other"
        XCTAssertNil(flow.checks)
        await flow.register()
        XCTAssertEqual(flow.checks?.lettersAndDigits, false)
        XCTAssertEqual(flow.checks?.matches, false)
        let count = await api.registrations
        XCTAssertEqual(count, 0)
        flow.confirmation = "no-digits"
        XCTAssertNil(flow.checks)
        flow.back()
        await flow.checkContact()
        XCTAssertEqual(flow.password, "no-digits")
        XCTAssertEqual(flow.confirmation, flow.password)
        XCTAssertNil(flow.checks)
        flow.back()
        flow.back()
        XCTAssertEqual(flow.screen, .welcome)
        XCTAssertTrue(flow.password.isEmpty)
    }

    @MainActor func testRegisterRetrySuccessRestoreLogoutAndLogin() async {
        let api = FixtureAPI()
        let tokens = MemoryTokens()
        let flow = await registration(api, tokens: tokens)
        await flow.checkContact()
        flow.password = "correct123"
        flow.confirmation = "correct123"
        await api.fail(with: .offline)
        await flow.register()
        XCTAssertEqual(flow.screen, .password)
        XCTAssertEqual(flow.password, flow.confirmation)
        XCTAssertEqual(flow.checks?.allPassed, true)
        await api.fail(with: .none)
        await flow.register()
        XCTAssertEqual(flow.screen, .success)
        let names = await api.receivedNames
        let normalized = await api.receivedContact
        XCTAssertEqual(names, ["Анна", "Иванова"])
        XCTAssertEqual(normalized, "+79991234567")
        XCTAssertTrue(flow.password.isEmpty)
        XCTAssertEqual(tokens.value, "new-session")
        flow.showHome()
        let reopened = AuthFlow(api: api, tokens: tokens)
        await reopened.restore()
        XCTAssertEqual(reopened.screen, .home)
        await reopened.logout()
        XCTAssertEqual(reopened.screen, .welcome)
        XCTAssertNil(tokens.value)
        reopened.startLogin()
        reopened.contact = "79991234567"
        reopened.password = "incorrect"
        await reopened.login()
        XCTAssertNotNil(reopened.errors[.password])
        XCTAssertNil(tokens.value)
        reopened.password = "correct123"
        await reopened.login()
        XCTAssertEqual(reopened.screen, .home)
        XCTAssertEqual(tokens.value, "login-session")
    }

    @MainActor func testServerCanRejectTheContactAfterAvailabilityCheck() async {
        let api = FixtureAPI()
        let flow = await registration(api)
        await flow.checkContact()
        flow.password = "correct123"
        flow.confirmation = flow.password
        await api.fail(with: .takenOnRegister)
        await flow.register()
        XCTAssertEqual(flow.screen, .registration)
        XCTAssertTrue(flow.contactTaken)
        XCTAssertNotNil(flow.errors[.contact])
    }

    @MainActor func testServerFieldErrorsAppearOnTheCorrectStep() async {
        let api = FixtureAPI()
        let flow = await registration(api)
        await flow.checkContact()
        flow.password = "correct123"
        flow.confirmation = flow.password
        await api.fail(with: .rejectedProfile)
        await flow.register()
        XCTAssertEqual(flow.screen, .registration)
        XCTAssertEqual(flow.errors[.firstName], "Проверьте имя")
        XCTAssertEqual(flow.errors[.contact], "Введите корректную почту")
        XCTAssertFalse(flow.contactTaken)
    }

    @MainActor func testNetworkFailureKeepsTheTokenAndExpiryClearsIt() async {
        let tokens = MemoryTokens()
        tokens.value = "existing"
        let api = FixtureAPI()
        await api.fail(with: .offline)
        let flow = AuthFlow(api: api, tokens: tokens)
        await flow.restore()
        XCTAssertEqual(flow.screen, .restoring)
        XCTAssertNotNil(flow.message)
        XCTAssertEqual(tokens.value, "existing")
        await api.fail(with: .expired)
        await flow.restore()
        XCTAssertEqual(flow.screen, .login)
        XCTAssertNil(tokens.value)
    }
}
