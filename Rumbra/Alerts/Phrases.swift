import AVFoundation
import Foundation

/// The language of spoken alerts. Automatic takes the first supported preferred language of the
/// device, otherwise English.
enum VoiceLanguage: String, CaseIterable, Identifiable {
    case automatic, en, es, pt, fr, it, de, nl
    static let key = "voiceLanguage"
    static var current: VoiceLanguage {
        UserDefaults.standard.string(forKey: key).flatMap(VoiceLanguage.init)?.resolved ?? .preferred
    }
    private static var preferred: VoiceLanguage {
        Locale.preferredLanguages.lazy.compactMap { identifier in
            Locale(identifier: identifier).language.languageCode.flatMap { VoiceLanguage(rawValue: $0.identifier) }
        }.first ?? .en
    }

    var id: String { rawValue }
    var resolved: VoiceLanguage { self == .automatic ? .preferred : self }
    var locale: Locale { Locale(identifier: resolved.rawValue) }
    /// The language's own name, such as "Français".
    var title: String {
        guard self != .automatic else { return String(localized: "Automatic (\(VoiceLanguage.preferred.title))") }
        return (locale.localizedString(forLanguageCode: rawValue) ?? rawValue).capitalized(with: locale)
    }

    /// The best installed voice: the region of the device or the language's home country first,
    /// then premium, enhanced and default quality.
    var voice: AVSpeechSynthesisVoice? {
        let language = resolved.rawValue
        let home = ["en": "GB", "pt": "PT"][language] ?? language.uppercased()
        let device = Locale.preferredLanguages.lazy.map(Locale.init(identifier:))
            .first { $0.language.languageCode?.identifier == language }?.region?.identifier
        func rank(_ voice: AVSpeechSynthesisVoice) -> (Int, Int) {
            let region = voice.language.split(separator: "-").last.map(String.init)
            return (region == device ? 2 : region == home ? 1 : 0, voice.quality.rawValue)
        }
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix(language + "-") && $0.voiceTraits.isDisjoint(with: [.isNoveltyVoice, .isPersonalVoice]) }
            .max { rank($0) < rank($1) } ?? AVSpeechSynthesisVoice(language: language)
    }

    var phrases: Phrases {
        switch resolved {
        case .es: Phrases(
            kinds: [.fixed: "Radar fijo", .section: "Punto de radar de tramo", .mobile: "Zona de vigilancia anunciada",
                    .recurring: "Zona habitual de radar móvil", .light: "Semáforo con cámara",
                    .other: "Zona de radar remolque", .reported: "Posible radar señalado"],
            ahead: "%@, a %@", nearby: "%@, cerca", metres: "metros", yards: "yardas", mile: "milla", miles: "millas",
            stretch: "Tramo de vigilancia de velocidad anunciado", zone: "Zona de peligro",
            off: "Los avisos de radar están desactivados por ley en este país", preview: "Avisos de Rumbra activados",
            locale: locale)
        case .pt: Phrases(
            kinds: [.fixed: "Radar fixo", .section: "Radar de velocidade média", .mobile: "Zona de fiscalização anunciada",
                    .recurring: "Zona habitual de radar móvel", .light: "Semáforo com câmara",
                    .other: "Zona de radar em reboque", .reported: "Possível radar assinalado"],
            ahead: "%@, a %@", nearby: "%@, perto", metres: "metros", yards: "jardas", mile: "milha", miles: "milhas",
            stretch: "Troço de fiscalização de velocidade anunciado", zone: "Zona de perigo",
            off: "Os alertas de radar estão desativados por lei neste país", preview: "Alertas do Rumbra ativados",
            locale: locale)
        case .fr: Phrases(
            kinds: [.fixed: "Radar fixe", .section: "Radar tronçon", .mobile: "Zone de contrôle annoncée",
                    .recurring: "Zone fréquente de radar mobile", .light: "Radar feu rouge",
                    .other: "Zone de radar remorque", .reported: "Possible radar signalé"],
            ahead: "%@, à %@", nearby: "%@, tout près", metres: "mètres", yards: "yards", mile: "mile", miles: "miles",
            stretch: "Tronçon de contrôle de vitesse annoncé", zone: "Zone de danger",
            off: "Les alertes radar sont interdites dans ce pays", preview: "Alertes Rumbra activées",
            locale: locale)
        case .it: Phrases(
            kinds: [.fixed: "Autovelox", .section: "Tutor", .mobile: "Zona di controllo annunciata",
                    .recurring: "Zona frequente di autovelox mobile", .light: "Semaforo con telecamera",
                    .other: "Zona di autovelox su rimorchio", .reported: "Possibile autovelox segnalato"],
            ahead: "%@ tra %@", nearby: "%@, qui vicino", metres: "metri", yards: "iarde", mile: "miglio", miles: "miglia",
            stretch: "Tratto di controllo della velocità annunciato", zone: "Zona di pericolo",
            off: "Gli avvisi autovelox sono vietati in questo paese", preview: "Avvisi di Rumbra attivati",
            locale: locale)
        case .de: Phrases(
            kinds: [.fixed: "Blitzer", .section: "Abschnittskontrolle", .mobile: "Angekündigte Radarkontrolle",
                    .recurring: "Häufige mobile Blitzerstelle", .light: "Rotlichtblitzer",
                    .other: "Standort für Blitzeranhänger", .reported: "Möglicher Blitzer"],
            ahead: "%@ in %@", nearby: "%@ direkt voraus", metres: "Metern", yards: "Yards", mile: "Meile", miles: "Meilen",
            stretch: "Angekündigter Kontrollabschnitt", zone: "Gefahrenzone",
            off: "Blitzerwarnungen sind in diesem Land gesetzlich verboten", preview: "Rumbra-Warnungen aktiviert",
            locale: locale)
        case .nl: Phrases(
            kinds: [.fixed: "Flitspaal", .section: "Trajectcontrole", .mobile: "Aangekondigde snelheidscontrole",
                    .recurring: "Bekende plek voor mobiele flitsers", .light: "Roodlichtcamera",
                    .other: "Plek voor flitsaanhanger", .reported: "Mogelijke flitser"],
            ahead: "%@ over %@", nearby: "%@, dichtbij", metres: "meter", yards: "yard", mile: "mijl", miles: "mijl",
            stretch: "Aangekondigd controletraject", zone: "Gevarenzone",
            off: "Flitserwaarschuwingen zijn in dit land wettelijk verboden", preview: "Rumbra-waarschuwingen aan",
            locale: locale)
        default: Phrases(
            kinds: [.fixed: "Speed camera", .section: "Average speed camera", .mobile: "Announced speed check zone",
                    .recurring: "Frequent mobile camera spot", .light: "Red light camera",
                    .other: "Speed trailer site", .reported: "Possible camera"],
            ahead: "%@ in %@", nearby: "%@ ahead", metres: "metres", yards: "yards", mile: "mile", miles: "miles",
            stretch: "Announced speed enforcement stretch", zone: "Danger zone",
            off: "Camera alerts are off by law in this country", preview: "Rumbra alerts are on",
            locale: locale)
        }
    }
}

/// What Rumbra says to the driver in one language. Short on purpose: it is heard while driving.
struct Phrases {
    let kinds: [Camera.Kind: String]
    let ahead, nearby: String
    let metres, yards, mile, miles: String
    let stretch, zone, off, preview: String
    let locale: Locale

    /// "Speed camera in 300 metres", rounded to 50 m or 50 yd, tenths of a mile beyond a quarter mile.
    func camera(_ kind: Camera.Kind, at meters: Double, imperial: Bool) -> String {
        let name = kinds[kind] ?? kind.title
        guard let distance = distance(meters, imperial: imperial) else { return String(format: nearby, name) }
        return String(format: ahead, name, distance)
    }

    private func distance(_ meters: Double, imperial: Bool) -> String? {
        let yards = meters / 0.9144
        guard imperial, yards >= 440 else {
            let steps = Int(((imperial ? yards : meters) / 50).rounded()) * 50
            return steps > 0 ? "\(steps) \(imperial ? self.yards : metres)" : nil
        }
        let tenths = (meters / 160.9344).rounded() / 10
        return tenths.formatted(.number.precision(.fractionLength(0...1)).locale(locale)) + " "
            + (tenths == 1 ? mile : miles)
    }
}
