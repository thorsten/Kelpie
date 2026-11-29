import Foundation
import KelpieKit

/// The provisioning profile a development build of the iPad app carries
/// (`embedded.mobileprovision`). When it expires, the app no longer starts and has to be
/// installed again from the Mac (SPEC.md 8).
public struct ProvisioningProfile: Sendable, Equatable {
    public var created: Date?
    public var expires: Date

    public init(created: Date?, expires: Date) {
        self.created = created
        self.expires = expires
    }

    /// Reads the two dates out of the file. It is a signed container around a property
    /// list in XML; the list is found by its first and last tag.
    public init?(data: Data) {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                  from: data[start.lowerBound..<end.upperBound], format: nil
              ) as? [String: Any],
              let expires = plist["ExpirationDate"] as? Date
        else { return nil }
        self.init(created: plist["CreationDate"] as? Date, expires: expires)
    }

    /// The profile of the running app. Nil in the simulator and for a build that came
    /// through the App Store or TestFlight, which carry none.
    public static func embedded(in bundle: Bundle = .main) -> ProvisioningProfile? {
        guard let url = bundle.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url)
        else { return nil }
        return ProvisioningProfile(data: data)
    }

    /// Whole days until the profile expires; 0 on its last day, negative afterwards.
    public func daysLeft(at now: Date) -> Int {
        Int((expires.timeIntervalSince(now) / 86_400).rounded(.down))
    }

    /// How many days ahead the app starts to warn: two weeks for a profile that lasts a
    /// year, two days for the week-long one of a free developer account, which would
    /// otherwise warn all the time.
    public var warningDays: Int {
        guard let created, expires.timeIntervalSince(created) < 60 * 86_400 else { return 14 }
        return 2
    }

    /// The date as the language writes it: "3. Dezember 2026", "December 3, 2026".
    public func expiryDate(_ language: Language) -> String {
        expires.formatted(
            Date.FormatStyle(date: .long, time: .omitted).locale(Locale(identifier: language.pick("de_DE", "en_US")))
        )
    }

    /// The warning to show at `now`, or nil while the expiry is further away than
    /// `warningDays`.
    public func warning(at now: Date, _ language: Language) -> String? {
        let days = daysLeft(at: now)
        guard days <= warningDays else { return nil }
        let reinstall = language.pick(
            "Danach startet sie nicht mehr: bitte vorher vom Mac aus neu installieren.",
            "After that it no longer starts: please install it again from the Mac before then."
        )
        let date = expiryDate(language)
        switch days {
        case ..<0:
            return language.pick(
                "Das Profil dieser App ist seit dem \(date) abgelaufen. Nach dem nächsten Beenden startet sie nicht mehr: bitte vom Mac aus neu installieren.",
                "This app's profile expired on \(date). Once it is closed it will not start again: please install it again from the Mac."
            )
        case 0:
            return language.pick("Diese App läuft heute ab. ", "This app expires today. ") + reinstall
        case 1:
            return language.pick("Diese App läuft morgen ab (\(date)). ", "This app expires tomorrow (\(date)). ") + reinstall
        default:
            return language.pick(
                "Diese App läuft in \(days) Tagen ab (\(date)). ", "This app expires in \(days) days (\(date)). "
            ) + reinstall
        }
    }
}
