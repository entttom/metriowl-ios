import Core
import Foundation
import Observation
import Strings

/// The start screen: address, check, confirmation, sign-in (spec mobile/app-connection).
@MainActor
@Observable
public final class ConnectModel {
    public enum Step: Equatable {
        case enterAddress
        case checking
        case confirm(FoundInstance, fromLink: Bool)
        case signingIn(FoundInstance)
    }

    public static let demoAddress = "https://demo.metriowl.com"

    public var address = ""
    public private(set) var step: Step = .enterAddress
    public private(set) var problem: InstanceProblem?
    public private(set) var signInError: String?
    /// The address to retry after a problem that may pass.
    private var lastChecked: String?

    let check: InstanceCheck
    let accounts: AccountService
    let device: @MainActor () -> DeviceInfo
    let onSignedIn: @MainActor (Account, Meta) -> Void
    /// Replaces the system browser (UI tests against the mock instance).
    public var browserOverride: AccountService.Browser?

    public init(
        check: InstanceCheck,
        accounts: AccountService,
        device: @escaping @MainActor () -> DeviceInfo = { DeviceInfo.current() },
        onSignedIn: @escaping @MainActor (Account, Meta) -> Void
    ) {
        self.check = check
        self.accounts = accounts
        self.device = device
        self.onSignedIn = onSignedIn
    }

    public var canContinue: Bool {
        !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && step == .enterAddress
    }

    public func checkAddress() async {
        await run(address, fromLink: false)
    }

    public func tryDemo() async {
        address = InstanceAddress.display(URL(string: Self.demoAddress)!)
        await run(Self.demoAddress, fromLink: false)
    }

    public func retry() async {
        guard let lastChecked else { return }
        await run(lastChecked, fromLink: false)
    }

    /// `https://metriowl.com/connect#<address>`: the address is shown and waits for confirmation.
    public func open(connectLink address: URL) async {
        self.address = InstanceAddress.display(address)
        await run(address.absoluteString, fromLink: true)
    }

    public func back() {
        step = .enterAddress
        problem = nil
        signInError = nil
    }

    func run(_ text: String, fromLink: Bool) async {
        problem = nil
        signInError = nil
        lastChecked = text
        step = .checking
        switch await check.check(text) {
        case .success(let instance):
            step = .confirm(instance, fromLink: fromLink)
        case .failure(let failure):
            problem = failure
            step = .enterAddress
        }
    }

    public func signIn(browser: @escaping AccountService.Browser) async {
        guard case .confirm(let instance, _) = step else { return }
        step = .signingIn(instance)
        signInError = nil
        do {
            switch try await accounts.signIn(to: instance, device: device(), browser: browserOverride ?? browser) {
            case .signedIn(let account):
                onSignedIn(account, instance.meta)
                step = .enterAddress
            case .cancelled:
                // Closed, declined, or mobile apps are off for the workspace: back to the start, no message.
                step = .enterAddress
            }
        } catch let error as AccountError {
            signInError = error.message
            step = .confirm(instance, fromLink: false)
        } catch let error as APIError {
            signInError = error.message
            step = .confirm(instance, fromLink: false)
        } catch {
            signInError = APIError.unreachable.message
            step = .confirm(instance, fromLink: false)
        }
    }
}
