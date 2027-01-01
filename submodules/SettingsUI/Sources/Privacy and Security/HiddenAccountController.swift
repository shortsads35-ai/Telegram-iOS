import Foundation
import UIKit
import UserNotifications
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import PresentationDataUtils
import AccountContext
import PasscodeUI
import PasscodeCore
import TelegramIntents

/// The server's language packs do not know these texts, so they are kept here in the two languages the app ships them in.
struct HiddenAccountStrings {
    private let isRussian: Bool

    init(_ strings: PresentationStrings) {
        self.isRussian = strings.baseLanguageCode.hasPrefix("ru")
    }

    var hideTitle: String { self.isRussian ? "Скрыть этот аккаунт" : "Hide This Account" }
    var showTitle: String { self.isRussian ? "Больше не скрывать аккаунт" : "Stop Hiding This Account" }
    var hideAction: String { self.isRussian ? "Продолжить" : "Continue" }
    var showAction: String { self.isRussian ? "Не скрывать" : "Stop Hiding" }

    var hideText: String {
        return self.isRussian
            ? "Вы придумаете для аккаунта второй код-пароль. Аккаунт исчезнет из приложения и будет открываться, только если ввести этот код на экране блокировки.\n\nУведомления и звонки скрытого аккаунта приходить не будут.\n\nЕсли забыть код, открыть аккаунт на этом телефоне не получится. Не отключайте основной код-пароль и не меняйте его длину: без него ввести второй код негде."
            : "You will choose a second passcode for this account. The account will disappear from the app and open only when that passcode is entered on the lock screen.\n\nA hidden account receives no notifications or calls.\n\nIf you forget the passcode, the account cannot be opened on this phone. Keep the main passcode on and its length unchanged: without it there is nowhere to enter the second one."
    }

    var needsAccountText: String {
        return self.isRussian
            ? "Сначала добавьте ещё один аккаунт. Он останется видимым, когда этот будет скрыт."
            : "Add another account first. It stays visible while this one is hidden."
    }

    var codeInUseText: String {
        return self.isRussian ? "Этот код не подходит. Придумайте другой." : "This passcode can't be used. Choose a different one."
    }

    var doneText: String {
        return self.isRussian
            ? "Аккаунт скрыт. Чтобы открыть его снова, заблокируйте приложение и введите второй код-пароль."
            : "The account is hidden. To open it again, lock the app and enter the second passcode."
    }

    var showText: String {
        return self.isRussian
            ? "Аккаунт снова будет виден в приложении, и второй код-пароль перестанет работать."
            : "The account will be visible in the app again, and its passcode will stop working."
    }
}

private enum HideAccountError: Error {
    case needsAccount
    case codeInUse
    case unavailable
}

private func presentAlert(context: AccountContext, text: String, action: @escaping () -> Void = {}) {
    let strings = context.sharedContext.currentPresentationData.with { $0 }.strings
    context.sharedContext.presentGlobalController(textAlertController(context: context, title: nil, text: text, actions: [
        TextAlertAction(type: .defaultAction, title: strings.Common_OK, action: action)
    ]), nil)
}

private func canHideAccount(records: [AccountRecord<TelegramAccountManagerTypes.Attribute>], id: AccountRecordId) -> AccountRecordId? {
    return records.first(where: { $0.id != id && !$0.isHiddenAccount && !$0.isLoggedOutAccount && $0.temporarySessionId == nil })?.id
}

private func hideAccount(context: AccountContext, code: String, kind: PasscodeKind) -> Signal<Never, HideAccountError> {
    let id = context.account.id
    let accountManager = context.sharedContext.accountManager
    return accountManager.transaction { transaction -> [PasscodeVerifier] in
        return transaction.getRecords().compactMap({ $0.hiddenAccountAttribute?.verifier })
    }
    |> castError(HideAccountError.self)
    // A serial queue: a concurrent one lets the completion overtake the value, which is then lost.
    |> deliverOn(Queue())
    |> mapToSignal { verifiers -> Signal<PasscodeVerifier, HideAccountError> in
        do {
            let store = PasscodeCredentialStore.shared
            guard try !store.isCurrentPasscode(code), try store.matchVerifier(code, verifiers: verifiers) == nil else {
                return .fail(.codeInUse)
            }
            return .single(try store.makeVerifier(code: code, kind: kind))
        } catch {
            return .fail(.unavailable)
        }
    }
    |> mapToSignal { verifier -> Signal<Never, HideAccountError> in
        return accountManager.transaction { transaction -> Bool in
            guard let visibleId = canHideAccount(records: transaction.getRecords(), id: id) else {
                return false
            }
            transaction.updateRecord(id, { record in
                guard let record else {
                    return nil
                }
                return AccountRecord(id: record.id, attributes: record.attributes + [.hiddenAccount(HiddenAccountAttribute(verifier: verifier))], temporarySessionId: record.temporarySessionId)
            })
            // The stored selection never names a hidden account. This one stays open until it is closed, which also
            // gives it time to take its notification tokens back from the server.
            transaction.setCurrentId(visibleId)
            accountManager.hiddenAccountSession.unlock(id: id)
            return true
        }
        |> castError(HideAccountError.self)
        |> mapToSignal { result -> Signal<Never, HideAccountError> in
            return result ? .complete() : .fail(.needsAccount)
        }
    }
}

private func showAccount(context: AccountContext) -> Signal<Never, NoError> {
    let id = context.account.id
    let accountManager = context.sharedContext.accountManager
    return accountManager.transaction { transaction -> Void in
        transaction.updateRecord(id, { record in
            guard let record else {
                return nil
            }
            let attributes = record.attributes.filter { attribute in
                if case .hiddenAccount = attribute {
                    return false
                } else {
                    return true
                }
            }
            return AccountRecord(id: record.id, attributes: attributes, temporarySessionId: record.temporarySessionId)
        })
        transaction.setCurrentId(id)
    }
    |> ignoreValues
    |> deliverOnMainQueue
    |> afterCompleted {
        accountManager.hiddenAccountSession.close()
    }
}

/// Traces of the account that iOS itself keeps.
private func removeSystemTraces() {
    UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    deleteAllSendMessageIntents()
}

private func hiddenAccountPasscodeController(context: AccountContext, challenge: PostboxAccessChallengeData) -> ViewController {
    let type: PasscodeEntryFieldType
    let kind: PasscodeKind
    switch challenge.passcodeKind {
    case .digits4:
        type = .digits4
        kind = .digits4
    case .digits6:
        type = .digits6
        kind = .digits6
    default:
        type = .alphanumeric
        kind = .alphanumeric
    }
    // The lock screen offers the main passcode's keyboard, so the second passcode has to be of the same type.
    let controller = PasscodeSetupController(context: context, mode: .setup(change: false, type), allowPasscodeTypeChange: false)
    var isSaving = false
    controller.complete = { [weak controller] code, _ in
        guard !isSaving else {
            return
        }
        isSaving = true
        controller?.view.isUserInteractionEnabled = false
        let _ = (hideAccount(context: context, code: code, kind: kind)
        |> deliverOnMainQueue).start(error: { error in
            let presentationStrings = context.sharedContext.currentPresentationData.with { $0 }.strings
            let strings = HiddenAccountStrings(presentationStrings)
            let text: String
            switch error {
            case .needsAccount:
                text = strings.needsAccountText
            case .codeInUse:
                text = strings.codeInUseText
            case .unavailable:
                text = presentationStrings.PasscodeSettings_UpdateError
            }
            let _ = (controller?.navigationController as? NavigationController)?.popViewController(animated: true)
            presentAlert(context: context, text: text)
        }, completed: {
            removeSystemTraces()
            let _ = (controller?.navigationController as? NavigationController)?.popViewController(animated: true)
            let strings = HiddenAccountStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
            presentAlert(context: context, text: strings.doneText)
        })
    }
    return controller
}

/// Starts hiding the account the settings belong to, or stops hiding it.
func openHiddenAccountSettings(context: AccountContext, push: @escaping (ViewController) -> Void, replace: @escaping (ViewController) -> Void) {
    let accountManager = context.sharedContext.accountManager
    let id = context.account.id
    let presentationStrings = context.sharedContext.currentPresentationData.with { $0 }.strings
    let strings = HiddenAccountStrings(presentationStrings)

    let _ = (accountManager.transaction { transaction -> (isHidden: Bool, canHide: Bool) in
        let records = transaction.getRecords()
        return (records.first(where: { $0.id == id })?.isHiddenAccount ?? false, canHideAccount(records: records, id: id) != nil)
    }
    |> deliverOnMainQueue).start(next: { state in
        if state.isHidden {
            context.sharedContext.presentGlobalController(textAlertController(context: context, title: strings.showTitle, text: strings.showText, actions: [
                TextAlertAction(type: .genericAction, title: presentationStrings.Common_Cancel, action: {}),
                TextAlertAction(type: .defaultAction, title: strings.showAction, action: {
                    let _ = showAccount(context: context).start()
                })
            ]), nil)
            return
        }
        guard state.canHide else {
            presentAlert(context: context, text: strings.needsAccountText)
            return
        }
        context.sharedContext.presentGlobalController(textAlertController(context: context, title: strings.hideTitle, text: strings.hideText, actions: [
            TextAlertAction(type: .genericAction, title: presentationStrings.Common_Cancel, action: {}),
            TextAlertAction(type: .defaultAction, title: strings.hideAction, action: {
                // Asks for the main passcode, or has one set first.
                let _ = passcodeOptionsAccessController(context: context, replaceController: replace, authorizationCompleted: { result in
                    guard case let .success(session) = result else {
                        return
                    }
                    session.invalidate()
                    let _ = (accountManager.transaction { transaction -> PostboxAccessChallengeData in
                        return transaction.getAccessChallengeData()
                    }
                    |> deliverOnMainQueue).start(next: { challenge in
                        guard challenge.isLockable else {
                            return
                        }
                        replace(hiddenAccountPasscodeController(context: context, challenge: challenge))
                    })
                }).start(next: { controller in
                    if let controller {
                        push(controller)
                    }
                })
            })
        ]), nil)
    })
}
