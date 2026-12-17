import Foundation
import Testing
@testable import TokenStatsCore

// Kontoschlüssel (Konzept „Geräteabgleich“ §3.3): fest definierte Rechnung, damit jeder Rechner
// und später der Rust-Kern für dasselbe Konto denselben Schlüssel bildet.
@Suite struct UsageAccountKeyTests {
    @Test func claudeKeyIsTruncatedSha256WithPrefix() {
        let key = UsageAccountKey.claude(accountUuid: "a", organizationUuid: "o")
        // printf 'tokenstats:konto:v1:claude:a:o' | shasum -a 256 | cut -c1-32
        #expect(key == UsageAccountKey.hash("tokenstats:konto:v1:claude:a:o"))
        #expect(key?.count == 32)
        #expect(key?.allSatisfy(\.isHexDigit) == true)
    }

    @Test func knownValue() {
        #expect(UsageAccountKey.hash("abc") == "ba7816bf8f01cfea414140de5dae2223")
    }

    @Test func organizationSeparatesKeys() {
        let privat = UsageAccountKey.claude(accountUuid: "a", organizationUuid: "o1")
        let firma = UsageAccountKey.claude(accountUuid: "a", organizationUuid: "o2")
        #expect(privat != firma)
        #expect(UsageAccountKey.claude(accountUuid: "a", organizationUuid: nil)
            == UsageAccountKey.claude(accountUuid: "a", organizationUuid: ""))
    }

    @Test func providersNeverShareKeys() {
        #expect(UsageAccountKey.codex(accountID: "a") != UsageAccountKey.claude(accountUuid: "a", organizationUuid: nil))
        #expect(UsageAccountKey.codex(accountID: "a") == UsageAccountKey.hash("tokenstats:konto:v1:codex:a"))
    }

    @Test func emptyIdentifiersGiveNoKey() {
        #expect(UsageAccountKey.claude(accountUuid: "", organizationUuid: "o") == nil)
        #expect(UsageAccountKey.codex(accountID: "") == nil)
    }
}
