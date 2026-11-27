import SwiftUI
import DesignSystem
#if canImport(UserNotifications)
import UserNotifications
#endif

/// Über Xcode installiert, läuft Luna nur so lange, wie das Profil gilt
/// (mit kostenlosem Apple-Account 7 Tage). Danach startet die App nicht mehr,
/// bis man sie neu aus Xcode aufs Gerät spielt.
enum AppAblauf {
    /// Zeitraum des Profils, das in der App steckt.
    struct Profil: Equatable, Sendable {
        let erstellt: Date
        let ablauf: Date

        /// Anteil der Laufzeit, der noch übrig ist (1 = gerade installiert, 0 = abgelaufen).
        func rest(jetzt: Date = .now) -> Double {
            let gesamt = ablauf.timeIntervalSince(erstellt)
            guard gesamt > 0 else { return 0 }
            return min(1, max(0, ablauf.timeIntervalSince(jetzt) / gesamt))
        }
    }

    /// Ab dieser Restzeit warnt Luna in der App und per Mitteilung.
    static let warnZeit: TimeInterval = 24 * 60 * 60

    /// Profil dieser Installation. `nil` bei TestFlight, App Store, Simulator und auf dem Mac:
    /// Dort gibt es kein Ablaufdatum.
    static let profil: Profil? = {
        #if os(iOS) && !targetEnvironment(simulator)
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let daten = try? Data(contentsOf: url) else { return nil }
        return lies(daten)
        #else
        return nil
        #endif
    }()

    /// Liest Erstell- und Ablaufdatum aus einer `.mobileprovision`.
    /// Die Datei ist signiert (CMS); mitten darin steht eine normale XML-Plist.
    static func lies(_ daten: Data) -> Profil? {
        guard let anfang = daten.range(of: Data("<?xml".utf8)),
              let ende = daten.range(of: Data("</plist>".utf8), in: anfang.lowerBound..<daten.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                from: daten[anfang.lowerBound..<ende.upperBound], options: [], format: nil) as? [String: Any],
              let ablauf = plist["ExpirationDate"] as? Date
        else { return nil }
        let erstellt = plist["CreationDate"] as? Date ?? ablauf.addingTimeInterval(-7 * 24 * 60 * 60)
        return Profil(erstellt: erstellt, ablauf: ablauf)
    }

    /// Restzeit als kurzer Text: „6 Tage, 4 Std.“, „3 Std., 12 Min.“, „8 Min.“, „abgelaufen“.
    static func restText(bis ablauf: Date, jetzt: Date = .now) -> String {
        let sekunden = Int(ablauf.timeIntervalSince(jetzt))
        guard sekunden > 0 else { return "abgelaufen" }
        let minuten = sekunden / 60, stunden = minuten / 60, tage = stunden / 24
        if tage > 0 {
            let s = stunden % 24
            return "\(tage) \(tage == 1 ? "Tag" : "Tage")" + (s > 0 ? ", \(s) Std." : "")
        }
        if stunden > 0 {
            let m = minuten % 60
            return "\(stunden) Std." + (m > 0 ? ", \(m) Min." : "")
        }
        return "\(max(1, minuten)) Min."
    }

    /// Bald so weit? (letzter Tag)
    static func warnen(jetzt: Date = .now) -> Bool {
        guard let profil else { return false }
        return profil.ablauf.timeIntervalSince(jetzt) <= warnZeit
    }

    /// Stunden vor Ablauf, zu denen eine Mitteilung kommt.
    static let mitteilungsStunden = [24, 12, 3, 2, 1]

    /// Titel und Text der Mitteilung so viele Stunden vor Ablauf.
    static func mitteilung(stunden: Int) -> (titel: String, text: String) {
        let titel = stunden == 24 ? "Luna läuft morgen ab"
            : stunden == 1 ? "Luna läuft in 1 Stunde ab"
            : "Luna läuft in \(stunden) Stunden ab"
        let text = stunden >= 12
            ? "Nur noch \(stunden) Stunden, dann startet Luna nicht mehr. Spiel die App vorher neu über Xcode auf dein Gerät."
            : "Danach startet Luna nicht mehr. Schließ dein Gerät an den Mac an und starte die App neu aus Xcode."
        return (titel, text)
    }

    /// Mitteilungen für den letzten Tag anmelden: 24, 12, 3, 2 und 1 Stunde vorher.
    /// Bei jedem Start neu, denn nach einer neuen Installation aus Xcode gilt ein neues Datum.
    @MainActor
    static func planeMitteilungen() {
        #if os(iOS) && !targetEnvironment(simulator)
        guard let profil else { return }
        // (Die alten Kennungen auch, falls noch Mitteilungen aus der vorigen Version geplant sind.)
        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: ["luna.ablauf.tag", "luna.ablauf.stunden"] + mitteilungsStunden.map { "luna.ablauf.\($0)h" })
        let termine: [(String, TimeInterval, String, String)] = mitteilungsStunden.map { h in
            let m = mitteilung(stunden: h)
            return ("luna.ablauf.\(h)h", TimeInterval(h) * 60 * 60, m.titel, m.text)
        }
        let jetzt = Date.now
        let faellig = termine.filter { profil.ablauf.addingTimeInterval(-$0.1) > jetzt }
        guard !faellig.isEmpty else { return }
        Task {
            let zentrale = UNUserNotificationCenter.current()
            guard (try? await zentrale.requestAuthorization(options: [.alert, .sound])) == true else { return }
            for (kennung, vorher, titel, text) in faellig {
                let inhalt = UNMutableNotificationContent()
                inhalt.title = titel
                inhalt.body = text
                inhalt.sound = .default
                let zeitpunkt = profil.ablauf.addingTimeInterval(-vorher).timeIntervalSinceNow
                guard zeitpunkt > 1 else { continue }
                let ausloeser = UNTimeIntervalNotificationTrigger(timeInterval: zeitpunkt, repeats: false)
                try? await zentrale.add(UNNotificationRequest(identifier: kennung, content: inhalt, trigger: ausloeser))
            }
        }
        #endif
    }
}

/// Countdown in den Einstellungen (nur bei Installation über Xcode).
@MainActor
struct AblaufAbschnitt: View {
    let profil: AppAblauf.Profil

    var body: some View {
        Section {
            TimelineView(.periodic(from: .now, by: 30)) { kontext in
                let jetzt = kontext.date
                let bald = profil.ablauf.timeIntervalSince(jetzt) <= AppAblauf.warnZeit
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Label("Läuft ab in", systemImage: bald ? "exclamationmark.triangle.fill" : "hourglass")
                            .foregroundStyle(bald ? Color.orange : Color.primary)
                        Spacer()
                        Text(AppAblauf.restText(bis: profil.ablauf, jetzt: jetzt))
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(bald ? Color.orange : Color.primary)
                            .contentTransition(.numericText())
                    }
                    ProgressView(value: profil.rest(jetzt: jetzt))
                        .tint(bald ? Color.orange : LilithColor.nachtrose)
                    Text("Am \(profil.ablauf.formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute()))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
        } header: {
            Text("Installation über Xcode")
        } footer: {
            Text("Danach startet Luna nicht mehr. Spiel die App vorher neu über Xcode auf dein Gerät, dann beginnt die Zeit von vorn. Deine Anmeldung und Einstellungen bleiben erhalten. Am letzten Tag bekommst du Mitteilungen: 24, 12, 3, 2 und 1 Stunde vorher.")
        }
    }
}

/// Meldung in der App am letzten Tag (einmal pro Start).
@MainActor
struct AblaufHinweis: ViewModifier {
    @State private var zeige = false
    private static var schonGezeigt = false
    @Environment(\.scenePhase) private var szene

    func body(content: Content) -> some View {
        content
            .onAppear(perform: pruefe)
            .onChange(of: szene) { _, neu in if neu == .active { pruefe() } }
            .alert("Luna läuft bald ab", isPresented: $zeige) {
                Button("Verstanden", role: .cancel) {}
            } message: {
                if let profil = AppAblauf.profil {
                    Text("Noch \(AppAblauf.restText(bis: profil.ablauf)), dann startet Luna nicht mehr. Spiel die App vorher neu über Xcode auf dein Gerät. Deine Anmeldung und Einstellungen bleiben erhalten.")
                }
            }
    }

    private func pruefe() {
        guard !Self.schonGezeigt, AppAblauf.warnen() else { return }
        Self.schonGezeigt = true
        zeige = true
    }
}

extension View {
    /// Warnt am letzten Tag, bevor eine Installation über Xcode abläuft.
    func lunaAblaufHinweis() -> some View { modifier(AblaufHinweis()) }
}
