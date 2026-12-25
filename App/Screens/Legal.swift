import SwiftUI

/// Placeholders to fill in before release. Nowhere else in the app names the company or its address.
/// The text here follows store/privacy-policy.md and store/terms-and-rules.md.
let companyName = "[COMPANY NAME]"
let supportEmail = "[SUPPORT EMAIL]"
let companyAddress = "[ADDRESS]"
let emailProvider = "[EMAIL PROVIDER]"
let effectiveDate = "[DATE]"
let backupPeriod = "[PERIOD]"
let liabilityTerms = "[LIABILITY AND GOVERNING LAW]"

enum LegalPage: String, Identifiable {
    case privacy = "Privacy policy"
    case terms = "Terms"
    case rules = "Community rules"
    case contact = "Contact"
    case licences = "Acknowledgements"

    var id: String { rawValue }

    var text: [String] {
        switch self {
        case .privacy:
            ["Effective \(effectiveDate). \(companyName), \(companyAddress), runs \(appName). Contact: \(supportEmail).",
             "On our server: your email, display name and birth date; each entry's time and time zone, when you logged it, whether you approached and whether you posted it; your invites, friend requests, friends, blocks, reactions and reports, and when you entered a wrong invite code.",
             "On iOS 26 or later, Apple may share your age range with the app. We use it to check your age group and do not store it.",
             "Only on your devices: contacts you save, whether you got one, and selfies. We never receive these. Saved contacts and selfies are left out of device backups, so they do not move to a new phone. Your entries may be included in your own iPhone backup (for example iCloud Backup), which we cannot read.",
             "Accepted friends see your name, counts and score, including entries you have not posted. Counts are by day, so friends can tell which days have entries and approaches.",
             "They see the times of your entries only for days you post.",
             "Someone you send a friend request to, by using their invite code, sees your name.",
             "Nobody sees your birth date or email in the app.",
             "We use your data only to run the app and keep it safe, with your agreement. No ads, no sale of data, no tracking.",
             "Supabase hosts our server. \(emailProvider) sends sign-in codes and so receives your email address. Both must protect your data as well as we do.",
             "We keep your data until you delete it. You > Delete account removes your account and entries from our server and erases this app's account data on that iPhone. Safety reports are kept for 12 months, even after an account is deleted. Backups expire within \(backupPeriod).",
             "To see, correct or delete your data, or to withdraw your agreement, write to \(supportEmail). Withdrawing means closing the account.",
             "\(appName) is for ages 14 and over. A parent who believes a child under 14 has an account should write to us and we will delete it.",
             "We will post changes here with a new date, and tell you in the app if they are significant."]
        case .terms:
            ["Effective \(effectiveDate). These terms and the community rules are an agreement between you and \(companyName). By creating an account you agree to them.",
             "You must be 14 or older. If you are under 18, a parent or guardian should agree to these terms with you.",
             "One account per person, with your true birth date.",
             "You are responsible for what you do offline. The app does not tell you anyone is interested in you, and does not encourage approaching anyone who has not welcomed it.",
             "You can stop and delete your account at any time.",
             "The app is provided as it is, to the extent the law allows. \(liabilityTerms)",
             "Apple is not a party to these terms. Apple's standard licence also applies to the app.",
             "Contact: \(supportEmail)."]
        case .rules:
            ["Log only what happened to you. A sign is your guess, not their consent.",
             "A no, or no reply, ends it. Never follow, pressure or pester.",
             "Never record, photograph, name or describe the other person, including in a selfie or display name.",
             "Don't approach where it isn't safe or welcome. Under 18, don't approach adults. 18 or over, don't approach anyone under 18.",
             "No bullying, sexual content, hate or fake age.",
             "See a problem? Report or block. In danger, call emergency services.",
             "There is no tolerance for objectionable content or abusive users. We review reports within 24 hours and may remove content or close accounts."]
        case .contact:
            ["Write to \(supportEmail). Reports are read within 24 hours."]
        case .licences:
            [Bundle.main.url(forResource: "OFL", withExtension: "txt")
                .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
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
            Button("Close") { dismiss() }.buttonStyle(.app(.secondary))
        }
    }
}
