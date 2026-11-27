import Foundation
import Testing
@testable import AppFeature

@Suite("App-Ablauf (Xcode-Installation)")
struct AppAblaufTests {
    @Test("Datum wird aus einer signierten .mobileprovision gelesen")
    func profilLesen() throws {
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
        <key>CreationDate</key><date>2026-11-20T10:00:00Z</date>
        <key>ExpirationDate</key><date>2026-11-27T10:00:00Z</date>
        <key>Name</key><string>iOS Team Provisioning Profile: *</string>
        </dict></plist>
        """
        // Wie in echt: Binärer Kopf und Signatur um die Plist herum.
        var daten = Data([0x30, 0x82, 0x1F, 0x00, 0x06, 0x09])
        daten.append(Data(plist.utf8))
        daten.append(Data([0xA0, 0x82, 0x0B, 0x00, 0xFF]))
        let profil = try #require(AppAblauf.lies(daten))
        #expect(profil.ablauf == ISO8601DateFormatter().date(from: "2026-11-27T10:00:00Z"))
        #expect(profil.erstellt == ISO8601DateFormatter().date(from: "2026-11-20T10:00:00Z"))
        let mitte = profil.erstellt.addingTimeInterval(3.5 * 24 * 3600)
        #expect(abs(profil.rest(jetzt: mitte) - 0.5) < 0.0001)
        #expect(profil.rest(jetzt: profil.ablauf.addingTimeInterval(60)) == 0)
    }

    @Test("Ohne Plist kein Profil")
    func kaputt() {
        #expect(AppAblauf.lies(Data("nichts".utf8)) == nil)
    }

    @Test("Restzeit als Text")
    func text() {
        let jetzt = Date(timeIntervalSince1970: 0)
        func t(_ s: TimeInterval) -> String { AppAblauf.restText(bis: jetzt.addingTimeInterval(s), jetzt: jetzt) }
        #expect(t(6 * 86400 + 4 * 3600 + 59) == "6 Tage, 4 Std.")
        #expect(t(86400) == "1 Tag")
        #expect(t(3 * 3600 + 12 * 60) == "3 Std., 12 Min.")
        #expect(t(2 * 3600) == "2 Std.")
        #expect(t(8 * 60 + 30) == "8 Min.")
        #expect(t(20) == "1 Min.")
        #expect(t(-5) == "abgelaufen")
    }

    @Test("Mitteilungen am letzten Tag: 24, 12, 3, 2 und 1 Stunde vorher")
    func mitteilungen() {
        #expect(AppAblauf.mitteilungsStunden == [24, 12, 3, 2, 1])
        #expect(AppAblauf.mitteilung(stunden: 24).titel == "Luna läuft morgen ab")
        #expect(AppAblauf.mitteilung(stunden: 12).titel == "Luna läuft in 12 Stunden ab")
        #expect(AppAblauf.mitteilung(stunden: 3).titel == "Luna läuft in 3 Stunden ab")
        #expect(AppAblauf.mitteilung(stunden: 1).titel == "Luna läuft in 1 Stunde ab")
    }
}
