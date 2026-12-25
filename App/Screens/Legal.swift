import SwiftUI

/// Placeholders to fill in before release. Nowhere else names the company or its address.
let companyName = "[COMPANY]"
let supportEmail = "[SUPPORT EMAIL]"

enum LegalPage: String, Identifiable {
    case privacy = "Privacy policy"
    case rules = "Community rules"
    case contact = "Contact"
    case licences = "Acknowledgements"

    var id: String { rawValue }

    var text: [String] {
        switch self {
        case .privacy:
            ["\(companyName) runs \(appName). Contact: \(supportEmail).",
             "On our server: your email, display name and birth date; each entry's time, time zone and whether you approached; invites, friends, blocks, reactions and reports.",
             "Only on your devices: contacts, whether you got one, and selfies.",
             "We never receive these. Saved contacts and selfies are left out of device backups, so they do not move to a new phone. Your entries may be included in your own iPhone backup (for example iCloud Backup), which we cannot read.",
             "We use it only to run the app and keep it safe, with your agreement.",
             "Friends see your name and counts, including entries you haven't posted, and the entries you post.",
             "Providers: Supabase (hosting) and an email service that sends login codes, with equal protection. No sale, ads or tracking.",
             "We keep it until you delete it. Delete account removes your account and entries. Safety reports are kept for 12 months.",
             "You can ask to see, correct or delete your data, or withdraw agreement, at \(supportEmail).",
             "For ages 14 and over. Parents of under-14s: write to us."]
        case .rules:
            ["Log only what happened to you. A sign is your guess, not their consent.",
             "A no, or no reply, ends it. Never follow, pressure or pester.",
             "Never record, photograph, name or describe the other person, including in a selfie or display name.",
             "Don't approach where it isn't safe or welcome, or adults if you are under 18 (or minors if you are an adult).",
             "No bullying, sexual content, hate or fake age.",
             "See a problem? Report or block. In danger, call emergency services.",
             "There is no tolerance for objectionable content or abusive users. We review reports within 24 hours and may remove content or close accounts.",
             "Breaking rules can cost content or your account."]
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
