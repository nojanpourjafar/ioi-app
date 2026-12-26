import SwiftUI

/// Placeholders to fill in before release. Nowhere else in the app names the company.
/// The text here follows store/privacy-policy.md and store/terms-and-rules.md.
let companyName = "[COMPANY NAME]"
let supportEmail = "[SUPPORT EMAIL]"
let effectiveDate = "[DATE]"
let serverCountry = "[SERVER COUNTRY]"

enum LegalPage: String, Identifiable {
    case privacy = "Privacy policy"
    case terms = "Terms"
    case rules = "Community rules"
    case contact = "Contact"
    case licences = "Acknowledgements"

    var id: String { rawValue }

    var text: [String] {
        #if WALK_BY
        return standardText + walkByText
        #else
        return standardText
        #endif
    }

    #if WALK_BY
    private var walkByText: [String] {
        switch self {
        case .privacy:
            ["Walk-by is optional and only for accounts aged 18 or over, by the birth date on our server. While its screen is open and switched on, your iPhone uses Bluetooth to check with iPhones nearby that have it on too whether you both pressed. If you both did, both show the same colour and word. No name or account passes between the phones, and we are never told who you met. The colour and word stay on your iPhone, are left out of backups and are hidden after 24 hours. Walk-by logs an IOI only if you tap to.",
             "What walk-by cannot stop. Any nearby Bluetooth program, not only a changed copy of this app, can tell that walk-by is on, find out that you pressed without anything showing on your iPhone, or answer yes so that you are shown a match. It may also be able to read your iPhone's name."]
        case .terms:
            ["Walk-by is for people 18 and over. It is the one place the app says someone nearby may be interested. A match does not prove who that is, or that anyone is."]
        case .rules, .contact, .licences:
            []
        }
    }
    #endif

    private var standardText: [String] {
        switch self {
        case .privacy:
            ["Effective \(effectiveDate). \(companyName) runs the \(appName) app. Contact: \(supportEmail). An entry is one sign of interest you logged, also called an IOI.",
             "What we keep on our server. Your email, display name and birth date, and a note if your iPhone's age range doesn't match that date. You have no password: you sign in with a code we email you.",
             "For each entry: its time and time zone, when you logged it, whether you approached, and whether you posted it.",
             "Your invites, friend requests, friends, blocks, reactions, weekly card ticks and reports, and when you entered a wrong invite code. We also remember which invite code you used, for 7 days or a little longer. A card tick is which week, which card and which friend.",
             "With a block: the name the person had when you blocked them. Only you see it in the app. It stays until you unblock them or either of you deletes their account.",
             "With a report: who sent it, who it is about, their display name and email address at the time, the entry if one was reported, the reason, the date and when we closed it.",
             "Sign-in records, which can include your IP address, device type and app version. They stay until you sign out or delete your account. Server logs at our host, which can include your email address, IP address, device type and app version. They are kept for up to 7 days, also after you delete your account.",
             "Your email is saved when you ask for a sign-up code, even if you don't finish. Write to us to delete it.",
             "On iOS 26 or later, Apple may share your age range with the app. The app sends only your age group to our server, to compare it with your birth date. The server doesn't store that group. It notes only if the two don't match. Your iPhone remembers if Apple's range put you under 14 or under 18, or if you typed a birth date under 14, also after you delete your account.",
             "What stays on your devices. Contacts you save, and whether you got one.",
             "Selfies.",
             "Your answers about how awkward you expected an approach to be and how it was, which are also left out of device backups.",
             "Whether you turned on the evening recap, a silent notification your iPhone sets by itself.",
             "We never receive these. Saved contacts and selfies are left out of device backups, so they do not move to a new phone. You can remove a selfie from its entry, or all saved contacts under You > Saved contacts, at any time. Your entries may be included in your own iPhone or Apple Watch backup (for example iCloud Backup), which we cannot read. Your iPhone also keeps a copy of what friends show you, for when you are offline, and which friends you reported, so no weekly card is offered with them.",
             "Signing out does not erase what is on your iPhone.",
             "Logging without opening the app. You can log with Siri, Shortcuts, the Action button, the app's Lock Screen or Control Center button, or its Home Screen widget. All but the widget also work while your iPhone is locked, so anyone holding it can log. The app answers without saying any names or counts. Apple handles what you say to Siri under its own privacy policy.",
             "Who sees what. Accepted friends see your name, counts and score, including entries you have not posted. Counts are by day, so friends can tell which days have entries and approaches. This includes days from before you became friends.",
             "A friend who checks your counts often can work out roughly when you logged or approached, even if you never post.",
             "When you post a day, friends see each posted entry: its time, time zone, when you logged it and whether you approached. Friends you add later see it too. To take a day back, play its recap and tap Unpost. You can do that today, and the next day until you log something new. After that, delete the entries. Someone may have seen it already, and a friend's phone may show it until it next updates.",
             "The friend you react to sees your reaction. Friends you both have can receive it too.",
             "Each week you and each friend have a shared card. If you tick it, your friend sees that only once they have ticked it too. Removing or blocking a friend deletes the ticks you two made and your reactions to each other.",
             "Someone you send a friend request to, by using their invite code, sees your name.",
             "We don't tell people that you reported or blocked them, though they may notice you are gone.",
             "A recap video you share shows your name, the date, the times of your entries and which ones you approached. Once shared or saved it is outside the app, and deleting your account doesn't remove it.",
             "Other users never see your birth date or email. We can see what is on our server, for example to handle a report.",
             "Why we use it. Only to run the app and keep it safe, with your agreement. No ads, no sale of data, no tracking.",
             "Who else handles it. Supabase hosts our server. Resend sends our sign-in codes, so it receives your email address and the code. It keeps a record of each email for 30 days. Both must protect your data as well as we do. Our server is in \(serverCountry), so your data may be handled outside your own country.",
             "Keeping and deleting. We keep your data until you delete it. If we remove an account for breaking the rules, we keep its sign-in record, with the email address, for as long as we run the app, so that address can't sign up again. Deleting an entry removes it from our server once your iPhone is online. We keep only its random ID, your account ID and its day, for up to 13 months, so another of your devices can't put it back.",
             "You > Delete account removes your account, entries, friends, blocks, reactions and card ticks from our server, and erases that account's data on that iPhone. Another iPhone signed in to the same account keeps its copy until you delete the app there. If it is interrupted, open the app again, or tap Delete account again, to finish. If you are signed out before our server confirms, the app still erases its copy on your iPhone, and your account may still be on our server: sign in and delete it again, or write to us. Your Apple Watch may keep recent entry times until you remove the watch app.",
             "Safety reports, including the reported person's display name and email address, are kept for 12 months from the day they are sent, even after an account is deleted. If you never finish signing up, your email address is deleted 30 days after you last signed in. Backups expire within 30 days. If we have to restore one, something you deleted in that time can come back: delete it again or write to us.",
             "Your choices. Sign out other devices, on the You tab, signs out your other devices. One already open can last up to an hour, and what is saved on them stays there. To see, correct or delete your data, or to withdraw your agreement, write to \(supportEmail). Withdrawing means closing the account. You can also complain to the privacy regulator where you live.",
             "Age. The \(appName) app is for ages 14 and over. A parent who believes a child under 14 has an account should write to us and we will delete it.",
             "Changes. We will post changes here with a new date, and tell you in the app if they are significant."]
        case .terms:
            ["Effective \(effectiveDate). These terms and the community rules are an agreement between you and \(companyName). By creating an account you agree to them.",
             "You must be 14 or older. If you are under 18, a parent or guardian should agree to these terms with you.",
             "One account per person, with your true birth date.",
             "You are responsible for what you do offline. The app does not tell you anyone is interested in you, and does not encourage approaching anyone who has not welcomed it.",
             "You can stop and delete your account at any time.",
             "The app is provided as it is, to the extent the law allows.",
             "Apple is not a party to these terms. Apple's standard licence also applies to the app.",
             "Contact: \(supportEmail)."]
        case .rules:
            ["Log only what happened to you. A sign is your guess, not their consent.",
             "A no, or no reply, ends it. Never follow, pressure or pester.",
             "Never record, photograph, name or describe the other person, including in a selfie or display name. Save a contact only if they gave it to you. It stays on your iPhone. Before you share a video, check that nobody could tell who it is about.",
             "Don't approach where it isn't safe or welcome. Under 18, don't approach adults. 18 or over, don't approach anyone under 18.",
             "No bullying, sexual content, hate or fake age.",
             "See a problem? Report or block. Reporting a person, not just a recap, also blocks them. In danger, call emergency services.",
             "There is no tolerance for objectionable content or abusive users. We review reports within 24 hours and may remove content or close accounts. If we closed your account and you think that was wrong, write to \(supportEmail)."]
        case .contact:
            ["Write to \(supportEmail). Reports are read within 24 hours."]
        case .licences:
            [Bundle.main.url(forResource: "OFL", withExtension: "txt")
                .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
                // Its rules of dashes are wider than a phone and wrap.
                .map { $0.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
                    .filter { !$0.hasPrefix("---") }.joined(separator: "\n")
                    // And its lines are broken for a terminal: join each paragraph, but not to its heading.
                    .replacingOccurrences(of: "(?<!\n|PREAMBLE|DEFINITIONS|CONDITIONS|TERMINATION|DISCLAIMER) *\n(?!\n)",
                                          with: " ", options: .regularExpression) }
                ?? "Sofia Sans Extra Condensed, SIL Open Font License 1.1."]
        }
    }
}

struct LegalScreen: View {
    @Environment(\.dismiss) var dismiss
    let page: LegalPage

    var body: some View {
        Page {
            Heading(page.rawValue, font: .title)
            ForEach(page.text, id: \.self) { Text($0) }
        } footer: {
            Button("Close") { dismiss() }.buttonStyle(.app(.quiet))
        }
    }
}
