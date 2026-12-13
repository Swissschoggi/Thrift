import Foundation

/// Lightweight moderation for user-entered text.
///
/// This is a starter list meant to catch casual misuse before content is
/// published. It is not a substitute for server-side moderation.
struct ContentFilterError: LocalizedError {
    let message: String

    init(message: String = ContentFilter.profanityMessage) {
        self.message = message
    }

    var errorDescription: String? { message }
}

enum ContentFilter {
    static let profanityMessage = "Please remove inappropriate language."
    static let advertisementMessage = "Ads and self-promotion aren't allowed here."
    static let illegalMessage = "We don't allow listings for drugs or weapons."

    private static let profanityTerms: [String] = [
        "asshole", "bastard", "bitch", "bullshit", "cunt", "dick", "dickhead",
        "douche", "douchebag", "fuck", "fucker", "fucking", "motherfucker",
        "prick", "pussy", "shit", "shithead", "slut", "twat", "whore",
        "retard", "retarded", "rape", "rapist", "nazi",
        "faggot", "fag", "dyke", "tranny", "nigger", "nigga", "chink", "spic",
        "kike", "wetback", "gook", "coon", "raghead"
    ]

    private static let illegalTerms: [String] = [
        // Drugs
        "cocaine", "heroin", "meth", "methamphetamine", "mdma", "ecstasy",
        "fentanyl", "marijuana", "cannabis", "lsd", "ketamine", "opium",
        "oxycodone", "percocet", "xanax", "adderall", "drugs", "drug dealer",
        "weed", "hashish", "psychedelics", "shrooms", "edibles", "ghb", "pcp",
        "dmt", "mescaline", "steroids", "tramadol", "codeine", "morphine",
        "whippets", "percs", "xans", "kush",

        // Weapons
        "weapon", "weapons", "firearm", "firearms", "handgun", "pistol",
        "revolver", "rifle", "shotgun", "ammo", "ammunition", "silencer",
        "suppressor", "machine gun", "assault rifle", "ar 15", "ar15",
        "ak 47", "ak47", "m16", "glock", "uzi", "explosive", "explosives",
        "grenade", "bomb", "tnt", "c4", "dynamite", "brass knuckles",
        "switchblade", "switch blade", "butterfly knife", "taser", "stun gun",
        "assault weapon", "automatic weapon", "ghost gun", "molotov"
    ]

    private static let advertisementPhrases: [String] = [
        "self promo", "self promotion", "self advertisement", "promo code",
        "discount code", "coupon code", "promo link", "buy now", "order now",
        "shop now", "click the link", "tap the link", "link in bio",
        "link below", "link in comments", "follow me", "follow us",
        "follow my shop", "dm me", "dm us", "dm for", "pm me", "message me",
        "message me for", "text me for", "contact me to buy",
        "contact us to buy", "text me to buy", "whatsapp me", "telegram me",
        "check out my shop", "check out my store", "check out our shop",
        "check out our store", "check out my instagram", "check out my page",
        "check out my profile", "check out my account", "check out my etsy",
        "check out my depop", "check out my poshmark", "check out my ebay",
        "visit my shop", "visit my store", "visit our shop", "visit our store",
        "visit my instagram", "shop my closet", "subscribe to my",
        "subscribe to our", "paid promotion", "sponsored post", "giveaway",
        "cash app", "cashapp", "venmo", "zelle", "paypal me", "western union",
        "moneygram", "onlyfans", "telegram", "whatsapp", "wickr"
    ]

    private static let repeatedRuns = try? NSRegularExpression(pattern: "(.)\\1{2,}")

    static func message(for texts: [String?]) -> String? {
        let source = texts.compactMap { $0 }
        let plain = source.map { normalize($0, leet: false) }.filter { !$0.isEmpty }
        let leet = source.map { normalize($0, leet: true) }.filter { !$0.isEmpty }

        // Check both forms so "ar-15" survives and "c0caine" is still caught.
        for text in plain + leet where containsAny(illegalTerms, in: text) {
            return illegalMessage
        }
        for text in plain + leet where containsAny(advertisementPhrases, in: text) {
            return advertisementMessage
        }
        for text in leet where containsAny(profanityTerms, in: text) {
            return profanityMessage
        }
        return nil
    }

    static func containsBlockedLanguage(_ text: String) -> Bool {
        message(for: [text]) != nil
    }

    private static func containsAny(_ terms: [String], in text: String) -> Bool {
        let padded = " \(text) "

        for term in terms where padded.contains(" \(term) ") {
            return true
        }

        // Catch spaced or punctuation-separated terms without matching inside
        // ordinary words like "class" or "Scunthorpe".
        let compact = text.replacingOccurrences(of: " ", with: "")
        for term in terms where term.count >= 6 && compact.contains(term) {
            return true
        }

        return false
    }

    private static func normalize(_ text: String, leet: Bool) -> String {
        let folded = text
            .folding(options: [.diacriticInsensitive], locale: .current)
            .lowercased()

        var mapped = ""
        for scalar in folded.unicodeScalars {
            if leet {
                switch scalar {
                case "0": mapped.append("o")
                case "1", "!": mapped.append("i")
                case "3": mapped.append("e")
                case "4", "@": mapped.append("a")
                case "5", "$": mapped.append("s")
                case "7": mapped.append("t")
                case "8": mapped.append("b")
                case "|": mapped.append("i")
                default:
                    if CharacterSet.alphanumerics.contains(scalar) {
                        mapped.append(String(scalar))
                    } else {
                        mapped.append(" ")
                    }
                }
            } else if CharacterSet.alphanumerics.contains(scalar) {
                mapped.append(String(scalar))
            } else {
                mapped.append(" ")
            }
        }

        if let repeatedRuns {
            let range = NSRange(mapped.startIndex..., in: mapped)
            mapped = repeatedRuns.stringByReplacingMatches(in: mapped,
                                                           range: range,
                                                           withTemplate: "$1")
        }

        return mapped.split(separator: " ").joined(separator: " ")
    }
}
