import SwiftUI
import UserNotifications

/// Phrase du jour ÉMIA en notification sur l'écran verrouillé, à l'heure choisie par la membre.
///
/// - Notifications locales : ni serveur, ni réseau, ni coût.
/// - iOS dessine lui-même la bulle (transparente selon la version et les réglages du téléphone).
/// - iOS garde 64 notifications en attente au maximum : on programme 60 jours d'avance
///   et on recharge à chaque ouverture de l'appli.
///
/// Par défaut : activée, chaque jour à 8 h, tant que la membre ne change rien.
/// Seule condition : elle accepte les notifications quand l'iPhone le demande.
///
/// À brancher :
/// 1. Écran « Mes notifications » : `ReglagePhraseDuJour(phrases: PHRASES)`
/// 2. À chaque passage de l'appli au premier plan :
///    `Task { await PhraseDuJour.programmer(phrases: PHRASES) }`
///
/// `PHRASES` doit être la même liste, dans le même ordre, que dans la version web.
enum PhraseDuJour {
    static let cleActive = "phrase.active"
    static let cleMinutes = "phrase.minutes"
    static let minutesParDefaut = 8 * 60
    private static let joursDavance = 60

    /// Même calcul que la version web : jour de l'année, puis on tourne dans la liste.
    static func phrase(pour date: Date, dans phrases: [String]) -> String? {
        guard !phrases.isEmpty,
              let jour = Calendar.current.ordinality(of: .day, in: .year, for: date) else { return nil }
        return phrases[(jour - 1) % phrases.count]
    }

    static func demanderAutorisation() async -> Bool {
        (try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func programmer(phrases: [String]) async {
        let centre = UNUserNotificationCenter.current()
        centre.removePendingNotificationRequests(withIdentifiers: (0..<joursDavance).map { "phrase-\($0)" })

        let reglages = UserDefaults.standard
        // Rien choisi = activée, à 8 h. iOS n'affiche sa demande d'autorisation qu'une seule fois.
        guard reglages.object(forKey: cleActive) as? Bool ?? true,
              await demanderAutorisation() else { return }
        let minutes = reglages.object(forKey: cleMinutes) as? Int ?? minutesParDefaut

        let calendrier = Calendar.current
        let maintenant = Date()
        for i in 0..<joursDavance {
            guard let jour = calendrier.date(byAdding: .day, value: i, to: maintenant),
                  let envoi = calendrier.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: jour),
                  envoi > maintenant,
                  let texte = phrase(pour: jour, dans: phrases) else { continue }

            let contenu = UNMutableNotificationContent()
            contenu.title = "ÉMIA"
            contenu.body = texte
            contenu.sound = .default

            let quand = calendrier.dateComponents([.year, .month, .day, .hour, .minute], from: envoi)
            let declencheur = UNCalendarNotificationTrigger(dateMatching: quand, repeats: false)
            try? await centre.add(UNNotificationRequest(identifier: "phrase-\(i)", content: contenu, trigger: declencheur))
        }
    }
}

/// Interrupteur + choix de l'heure, à poser dans « Mes notifications ».
struct ReglagePhraseDuJour: View {
    let phrases: [String]
    @AppStorage(PhraseDuJour.cleActive) private var active = true
    @AppStorage(PhraseDuJour.cleMinutes) private var minutes = PhraseDuJour.minutesParDefaut
    @State private var refusee = false

    private var heure: Binding<Date> {
        Binding(
            get: { Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date() },
            set: { date in
                let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                minutes = (c.hour ?? 8) * 60 + (c.minute ?? 0)
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Phrase du jour", isOn: $active)
            if active {
                DatePicker("Ton heure", selection: heure, displayedComponents: .hourAndMinute)
            }
            if refusee {
                Text("Active les notifications d'ÉMIA dans les Réglages de ton iPhone.")
                    .font(.footnote)
            }
        }
        // Relancé (et l'ancien annulé) à chaque changement : la petite attente évite de
        // tout reprogrammer pendant que la molette de l'heure tourne.
        .task(id: "\(active)-\(minutes)") {
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            if active {
                guard await PhraseDuJour.demanderAutorisation() else {
                    refusee = true
                    active = false
                    return
                }
                refusee = false
            }
            await PhraseDuJour.programmer(phrases: phrases)
        }
    }
}
