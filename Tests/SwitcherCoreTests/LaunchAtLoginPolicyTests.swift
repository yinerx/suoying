import Foundation
import XCTest
@testable import SwitcherCore

final class LaunchAtLoginPolicyTests: XCTestCase {
    private struct StubError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private final class MockService: LaunchAtLoginService {
        var status: LaunchAtLoginStatus
        var registerHandler: ((MockService) throws -> Void)?
        var unregisterHandler: ((MockService) throws -> Void)?
        private(set) var registerCalls = 0
        private(set) var unregisterCalls = 0

        init(status: LaunchAtLoginStatus) {
            self.status = status
        }

        func register() throws {
            registerCalls += 1
            if let registerHandler {
                try registerHandler(self)
            } else {
                status = .enabled
            }
        }

        func unregister() throws {
            unregisterCalls += 1
            if let unregisterHandler {
                try unregisterHandler(self)
            } else {
                status = .disabled
            }
        }
    }

    func testEnableFromDisabledRegistersAndReturnsEnabled() {
        let service = MockService(status: .disabled)
        let outcome = LaunchAtLoginCoordinator.setEnabled(true, using: service)
        XCTAssertEqual(outcome, .updated(.enabled))
        XCTAssertEqual(service.registerCalls, 1)
        XCTAssertEqual(service.unregisterCalls, 0)
    }

    func testEnableWhenAlreadyEnabledIsNoOp() {
        let service = MockService(status: .enabled)
        let outcome = LaunchAtLoginCoordinator.setEnabled(true, using: service)
        XCTAssertEqual(outcome, .updated(.enabled))
        XCTAssertEqual(service.registerCalls, 0)
    }

    func testEnableEnteringRequiresApprovalWithoutThrow() {
        let service = MockService(status: .disabled)
        service.registerHandler = { $0.status = .requiresApproval }
        let outcome = LaunchAtLoginCoordinator.setEnabled(true, using: service)
        XCTAssertEqual(outcome, .updated(.requiresApproval))
        XCTAssertEqual(service.registerCalls, 1)
    }

    func testEnableThrowsWhileStatusIsRequiresApprovalReturnsUpdated() {
        let service = MockService(status: .disabled)
        service.registerHandler = {
            $0.status = .requiresApproval
            throw StubError(message: "Operation not permitted")
        }
        let outcome = LaunchAtLoginCoordinator.setEnabled(true, using: service)
        XCTAssertEqual(outcome, .updated(.requiresApproval))
    }

    func testEnableFailureReturnsFailedWithCurrentStatusAndMessage() {
        let service = MockService(status: .disabled)
        service.registerHandler = { _ in
            throw StubError(message: "Invalid signature")
        }
        let outcome = LaunchAtLoginCoordinator.setEnabled(true, using: service)
        XCTAssertEqual(outcome, .failed(status: .disabled, message: "Invalid signature"))
    }

    func testDisableFromEnabledUnregistersAndReturnsDisabled() {
        let service = MockService(status: .enabled)
        let outcome = LaunchAtLoginCoordinator.setEnabled(false, using: service)
        XCTAssertEqual(outcome, .updated(.disabled))
        XCTAssertEqual(service.unregisterCalls, 1)
    }

    func testDisableFromRequiresApprovalUnregisters() {
        let service = MockService(status: .requiresApproval)
        let outcome = LaunchAtLoginCoordinator.setEnabled(false, using: service)
        XCTAssertEqual(outcome, .updated(.disabled))
        XCTAssertEqual(service.unregisterCalls, 1)
    }

    func testDisableWhenAlreadyDisabledOrUnavailableIsNoOp() {
        let disabled = MockService(status: .disabled)
        XCTAssertEqual(LaunchAtLoginCoordinator.setEnabled(false, using: disabled), .updated(.disabled))
        XCTAssertEqual(disabled.unregisterCalls, 0)

        let unavailable = MockService(status: .unavailable)
        XCTAssertEqual(LaunchAtLoginCoordinator.setEnabled(false, using: unavailable), .updated(.unavailable))
        XCTAssertEqual(unavailable.unregisterCalls, 0)
    }

    func testDisableThrowsWhenAlreadyDisabledSettlesToUpdated() {
        let service = MockService(status: .enabled)
        service.unregisterHandler = {
            $0.status = .disabled
            throw StubError(message: "Already removed")
        }
        XCTAssertEqual(LaunchAtLoginCoordinator.setEnabled(false, using: service), .updated(.disabled))
    }

    func testDisableFailureReturnsFailedWithCurrentStatus() {
        let service = MockService(status: .enabled)
        service.unregisterHandler = { _ in
            throw StubError(message: "BTM error")
        }
        XCTAssertEqual(
            LaunchAtLoginCoordinator.setEnabled(false, using: service),
            .failed(status: .enabled, message: "BTM error")
        )
    }

    func testMenuActionsForAllStatuses() {
        XCTAssertEqual(LaunchAtLoginCoordinator.menuAction(for: .enabled), .setEnabled(false))
        XCTAssertEqual(LaunchAtLoginCoordinator.menuAction(for: .disabled), .setEnabled(true))
        XCTAssertEqual(LaunchAtLoginCoordinator.menuAction(for: .unavailable), .setEnabled(true))
        XCTAssertEqual(LaunchAtLoginCoordinator.menuAction(for: .requiresApproval), .openSystemSettings)
    }
}
