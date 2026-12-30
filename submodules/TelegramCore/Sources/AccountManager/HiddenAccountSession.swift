import Foundation
import SwiftSignalKit

/// Which hidden account is open in this process. It is never written to disk: a new process, and every extension,
/// starts with all hidden accounts locked.
public final class HiddenAccountSession {
    private let lock = NSRecursiveLock()
    private var unlockedIdValue: AccountRecordId?
    private var isCallActive = false
    private var shouldLockAfterCall = false

    private let unlockedIdPromise = ValuePromise<AccountRecordId?>(nil, ignoreRepeated: true)
    private let isCallActivePromise = ValuePromise<Bool>(false, ignoreRepeated: true)
    private let primaryIdPromise = ValuePromise<AccountRecordId?>(nil, ignoreRepeated: true)

    init() {
    }

    public var currentUnlockedId: AccountRecordId? {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.unlockedIdValue
    }

    public var unlockedId: Signal<AccountRecordId?, NoError> {
        return self.unlockedIdPromise.get()
    }

    public var hasActiveCall: Signal<Bool, NoError> {
        return self.isCallActivePromise.get()
    }

    /// The account the app shows, as last published.
    public var primaryId: Signal<AccountRecordId?, NoError> {
        return self.primaryIdPromise.get()
    }

    public func unlock(id: AccountRecordId) {
        self.lock.lock()
        defer { self.lock.unlock() }
        self.shouldLockAfterCall = false
        self.unlockedIdValue = id
        self.unlockedIdPromise.set(id)
    }

    public func close() {
        self.lock.lock()
        defer { self.lock.unlock() }
        self.shouldLockAfterCall = false
        self.unlockedIdValue = nil
        self.unlockedIdPromise.set(nil)
    }

    /// Closes the hidden account now, or when the call that is going on has ended.
    public func closeUnlessInCall() {
        self.lock.lock()
        defer { self.lock.unlock() }
        if self.isCallActive && self.unlockedIdValue != nil {
            self.shouldLockAfterCall = true
        } else {
            self.close()
        }
    }

    public func updateHasActiveCall(_ value: Bool) {
        self.lock.lock()
        defer { self.lock.unlock() }
        self.isCallActive = value
        if !value && self.shouldLockAfterCall {
            self.close()
        }
        self.isCallActivePromise.set(value)
    }

    public func updatePrimaryId(_ id: AccountRecordId?) {
        self.primaryIdPromise.set(id)
    }

    /// Selecting another account, by hand or by signing in, leaves the hidden one.
    func currentAccountWillChange(to id: AccountRecordId) {
        self.lock.lock()
        defer { self.lock.unlock() }
        if self.unlockedIdValue != nil && self.unlockedIdValue != id {
            self.close()
        }
    }
}

public extension AccountRecord where Attribute == TelegramAccountRecordAttribute {
    var hiddenAccountAttribute: HiddenAccountAttribute? {
        for attribute in self.attributes {
            if case let .hiddenAccount(value) = attribute {
                return value
            }
        }
        return nil
    }

    var isHiddenAccount: Bool {
        return self.hiddenAccountAttribute != nil
    }

    var isLoggedOutAccount: Bool {
        return self.attributes.contains(where: { attribute in
            if case .loggedOut = attribute {
                return true
            } else {
                return false
            }
        })
    }
}

public extension AccountManager where Types == TelegramAccountManagerTypes {
    var hiddenAccountIds: Signal<Set<AccountRecordId>, NoError> {
        return self.accountRecords()
        |> map { view -> Set<AccountRecordId> in
            return Set(view.records.filter({ $0.isHiddenAccount }).map({ $0.id }))
        }
        |> distinctUntilChanged
    }
}
