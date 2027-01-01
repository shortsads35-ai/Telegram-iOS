import Foundation

/// The language packs come from Telegram's servers and call the app "Telegram". In the texts that name this app, rather
/// than the Telegram service, the name is replaced. Texts about the service (accounts, Premium, servers) stay as they are.
private let appBrandName = "Angerona"

private let appBrandKeyPrefixes: [String] = [
    "AccessDenied.",
    "EnterPasscode.",
    "Passcode.AppLockedAlert",
    "PasscodeSettings.LockTelegram",
    "PasscodeSettings.EncryptDataHelp",
    "Application.Name",
    "Widget.GalleryTitle",
    "Share.AuthTitle",
    "Share.AuthDescription",
    "Update.",
    "Contacts.AccessDenied",
    "Contacts.PermissionsText",
    "Contacts.LimitedAccess.Text",
    "Media.LimitedAccessText",
    "Attachment.LimitedMediaAccessText",
    "Attachment.CameraAccessText",
    "Permissions.CellularDataText",
    "Call.StatusIncoming",
    "Call.StatusOngoing",
    "Map.HomeAndWorkInfo"
]

func appBrandedString(key: String, value: String) -> String {
    if key == "Tour.Title1" {
        return appBrandName
    }
    guard value.contains("Telegram"), appBrandKeyPrefixes.contains(where: { key.hasPrefix($0) }) else {
        return value
    }
    return value.replacingOccurrences(of: "Telegram", with: appBrandName)
}

/// Telegram's API terms require the intro to say that the app uses the Telegram API.
func appBrandIntroText(languageCode: String) -> String {
    if languageCode.hasPrefix("ru") {
        return "Неофициальный мессенджер\nна основе **Telegram API**."
    } else if languageCode.hasPrefix("uk") {
        return "Неофіційний месенджер\nна основі **Telegram API**."
    } else {
        return "Unofficial messenger\nbuilt on the **Telegram API**."
    }
}
