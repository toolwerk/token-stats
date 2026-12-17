import CryptoKit
import Foundation

/// Kontoschlüssel für den Verbrauch je Konto (Konzept „Geräteabgleich“ §3.3): SHA-256 über die
/// Kontokennung mit festem Vorsatz, auf 32 Hex-Zeichen gekürzt. Jeder Rechner bildet für dasselbe
/// Konto denselben Schlüssel, ohne dass Kennung, E-Mail oder Bezeichnung gespeichert oder
/// übertragen werden. Aus E-Mail-Adressen wird bewusst kein Schlüssel gebildet (erratbar).
public enum UsageAccountKey {
    /// Länge des Schlüssels in Hex-Zeichen.
    public static let length = 32

    /// Claude: Konto und Organisation – derselbe Login kann ein eigenes Abo und einen Platz in
    /// einer Firma mit getrennten Kontingenten haben. Fehlt die Organisation, zählt sie als leer.
    public static func claude(accountUuid: String, organizationUuid: String?) -> String? {
        guard !accountUuid.isEmpty else { return nil }
        return hash("tokenstats:konto:v1:claude:" + accountUuid + ":" + (organizationUuid ?? ""))
    }

    /// Codex: ChatGPT-`account_id` (`auth.json`) bzw. `creator_account_id` (`session_meta`).
    public static func codex(accountID: String) -> String? {
        guard !accountID.isEmpty else { return nil }
        return hash("tokenstats:konto:v1:codex:" + accountID)
    }

    static func hash(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined().prefix(length).description
    }
}
