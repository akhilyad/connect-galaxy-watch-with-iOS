import Contacts
import Foundation

/// The name-to-number list the watch needs to call someone back by name. It goes to the watch over Bluetooth and nowhere else.
enum ContactsSender {
    private static let key = "sendContactsToWatch"
    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }

    static func turnOn() async -> Bool {
        let ok = (try? await CNContactStore().requestAccess(for: .contacts)) ?? false
        UserDefaults.standard.set(ok, forKey: key)
        return ok
    }

    static func turnOff() { UserDefaults.standard.set(false, forKey: key) }

    /// One "name<TAB>number" line per full name, first name and nickname, using each contact's first number.
    static func lines() -> [String] {
        guard isOn else { return [] }
        let request = CNContactFetchRequest(keysToFetch: [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactNicknameKey, CNContactPhoneNumbersKey] as [CNKeyDescriptor])
        var full: [String] = [], short: [String] = []
        try? CNContactStore().enumerateContacts(with: request) { c, _ in
            let number = (c.phoneNumbers.first?.value.stringValue ?? "").filter { $0.isNumber || $0 == "+" }
            guard number.count >= 3 else { return }
            func line(_ name: String) -> String { name.replacing(/[\t\n]/, with: " ") + "\t" + number }
            let name = [c.givenName, c.familyName].filter { !$0.isEmpty }.joined(separator: " ")
            if !name.isEmpty { full.append(line(name)) }
            for s in Set([c.givenName, c.nickname]) where !s.isEmpty && s != name { short.append(line(s)) }
        }
        return full + short   // the watch takes the first match, so a full name always wins over a first name
    }
}
