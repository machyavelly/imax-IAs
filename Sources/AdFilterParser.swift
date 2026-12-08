import Foundation

/// Turns filter lists in the Adblock Plus / AdGuard syntax (EasyList,
/// EasyPrivacy, AdGuard) into WebKit content-blocker rules. Only what WebKit
/// can do natively is kept; rules it can't express are skipped, never guessed.
struct ParsedFilters: Codable {
    /// Network rules, already in WebKit's JSON shape (trigger/action dictionaries).
    var block: [NetRule] = []
    var allow: [NetRule] = []
    /// Element-hiding selectors for every site.
    var generic: [String] = []
    /// Element-hiding selectors for some sites only.
    var site: [SiteRule] = []

    struct NetRule: Codable, Hashable {
        var filter: String
        var ifDomain: [String]? = nil
        var unlessDomain: [String]? = nil
        var types: [String]? = nil
        var loadType: String? = nil
        var caseSensitive = false
        /// "@@…$document": the whole site is let through.
        var wholeSite = false
    }

    struct SiteRule: Codable, Hashable {
        var domains: [String]
        var selectors: [String]
    }

    var ruleEstimate: Int { block.count + allow.count + generic.count / 250 + site.count }
}

enum AdFilterParser {

    static func parse(_ text: String) -> ParsedFilters {
        var result = ParsedFilters()
        var generic = Set<String>()
        var unhide = Set<String>()
        var siteSelectors: [String: [String]] = [:]   // "a.com,b.com" -> selectors

        text.enumerateLines { raw, _ in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("!"), !line.hasPrefix("[") else { return }

            if let range = line.range(of: "#@#") {
                if line[..<range.lowerBound].isEmpty { unhide.insert(String(line[range.upperBound...])) }
                return
            }
            // Extended or scriptlet syntax WebKit can't run: #?#, #$#, #%#, $$, ##+js, ##^.
            if line.contains("#?#") || line.contains("#$#") || line.contains("#%#") || line.contains("$$")
                || line.contains("#@$#") || line.contains("#@%#") { return }
            if let range = line.range(of: "##") {
                let domainsPart = String(line[..<range.lowerBound])
                let selector = String(line[range.upperBound...])
                guard isPlainSelector(selector) else { return }
                if domainsPart.isEmpty {
                    generic.insert(selector)
                } else {
                    let domains = domainsPart.split(separator: ",").map(String.init)
                    // Only positive domains; "~a.com" exceptions can't be combined.
                    guard domains.allSatisfy({ !$0.hasPrefix("~") && isASCIIHost($0) }) else { return }
                    siteSelectors[domains.sorted().joined(separator: ","), default: []].append(selector)
                }
                return
            }
            if let rule = network(line) {
                if rule.allow { result.allow.append(rule.rule) } else { result.block.append(rule.rule) }
            }
        }

        result.generic = generic.subtracting(unhide).sorted()
        result.site = siteSelectors.map { ParsedFilters.SiteRule(domains: $0.key.split(separator: ",").map(String.init),
                                                                  selectors: $0.value) }
            .sorted { $0.domains.joined() < $1.domains.joined() }
        // Same rule from two lists only once.
        result.block = Array(Set(result.block)).sorted { $0.filter < $1.filter }
        result.allow = Array(Set(result.allow)).sorted { $0.filter < $1.filter }
        return result
    }

    // MARK: Network rules

    private static let typeMap: [String: String] = [
        "script": "script", "image": "image", "stylesheet": "style-sheet", "font": "font",
        "media": "media", "xmlhttprequest": "fetch", "websocket": "websocket", "ping": "ping",
        "other": "other", "subdocument": "document", "popup": "popup"
    ]

    /// Options that don't change what is blocked, so the rule still holds.
    private static let harmless: Set<String> = ["important", "all", "~match-case"]

    private static func network(_ line: String) -> (rule: ParsedFilters.NetRule, allow: Bool)? {
        var text = line
        var allow = false
        if text.hasPrefix("@@") { allow = true; text.removeFirst(2) }

        var options: [String] = []
        if let dollar = text.lastIndex(of: "$") {
            let optionText = text[text.index(after: dollar)...]
            // A "$" inside the pattern itself (rare) isn't an option list.
            if !optionText.contains("/") {
                options = optionText.split(separator: ",").map { String($0).lowercased() }
                text = String(text[..<dollar])
            }
        }
        // Regular-expression rules use syntax WebKit doesn't accept.
        if text.hasPrefix("/") && text.hasSuffix("/") && text.count > 1 { return nil }

        var rule = ParsedFilters.NetRule(filter: "")
        var types: [String] = []
        for option in options {
            if option == "third-party" || option == "3p" { rule.loadType = "third-party"; continue }
            if option == "~third-party" || option == "1p" || option == "first-party" { rule.loadType = "first-party"; continue }
            if option == "match-case" { rule.caseSensitive = true; continue }
            if harmless.contains(option) { continue }
            if option == "document" || option == "doc" {
                guard allow else { return nil }
                rule.wholeSite = true
                continue
            }
            if option.hasPrefix("domain=") {
                let domains = option.dropFirst("domain=".count).split(separator: "|").map(String.init)
                let positive = domains.filter { !$0.hasPrefix("~") }
                let negative = domains.filter { $0.hasPrefix("~") }.map { String($0.dropFirst()) }
                guard positive.isEmpty || negative.isEmpty else { return nil }
                guard (positive + negative).allSatisfy(isASCIIHost) else { return nil }
                if !positive.isEmpty { rule.ifDomain = positive.map { "*" + $0 } }
                if !negative.isEmpty { rule.unlessDomain = negative.map { "*" + $0 } }
                continue
            }
            if let type = typeMap[option] { types.append(type); continue }
            if option.hasPrefix("~"), typeMap[String(option.dropFirst())] != nil { return nil }
            // redirect, csp, removeparam, generichide, … — not something WebKit rules can do.
            return nil
        }
        if !types.isEmpty { rule.types = Array(Set(types)).sorted() }

        if rule.wholeSite {
            // "@@||site.com^$document": let the whole site through.
            guard let host = plainHost(text) else { return nil }
            rule.filter = ".*"
            rule.ifDomain = ["*" + host]
            rule.unlessDomain = nil
            return (rule, true)
        }
        guard let regex = urlFilter(text) else { return nil }
        rule.filter = regex
        return (rule, allow)
    }

    /// "||ads.example.com^" -> "ads.example.com"
    private static func plainHost(_ pattern: String) -> String? {
        guard pattern.hasPrefix("||") else { return nil }
        var host = String(pattern.dropFirst(2))
        if host.hasSuffix("^") { host.removeLast() }
        if host.hasSuffix("/") { host.removeLast() }
        guard isASCIIHost(host), host.contains(".") else { return nil }
        return host.lowercased()
    }

    private static let allowedPatternCharacters = CharacterSet(
        charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._~/:%=&?*^|-,;@!+")

    /// The pattern as one of WebKit's limited regular expressions, or nil.
    static func urlFilter(_ pattern: String) -> String? {
        var text = pattern
        guard !text.isEmpty, text.unicodeScalars.allSatisfy({ allowedPatternCharacters.contains($0) }) else { return nil }

        var prefix = ""
        var suffix = ""
        if text.hasPrefix("||") {
            text.removeFirst(2)
            prefix = "^[^:]+://+([^:/]+\\.)?"
        } else if text.hasPrefix("|") {
            text.removeFirst()
            prefix = "^"
        }
        if text.hasSuffix("|") {
            text.removeLast()
            suffix = "$"
        }
        guard !text.contains("|") else { return nil }
        // Too short to be specific: "ad", "*ads*" would hit ordinary pages.
        let letters = text.filter { $0 != "*" && $0 != "^" }
        guard letters.count >= 4 else { return nil }
        // A leading "*" adds nothing to an unanchored pattern.
        while prefix.isEmpty && text.hasPrefix("*") { text.removeFirst() }
        while suffix.isEmpty && text.hasSuffix("*") { text.removeLast() }

        var out = prefix
        for char in text {
            switch char {
            case "*": out += ".*"
            case "^": out += "[/:?&=]"
            case ".", "?", "+", "(", ")", "[", "]", "{", "}", "\\", "$": out += "\\" + String(char)
            default: out.append(char)
            }
        }
        out += suffix
        // A trailing separator also matches the end of the address, which the
        // character class can't; drop it rather than miss the common case.
        if out.hasSuffix("[/:?&=]") && suffix.isEmpty {
            out = String(out.dropLast("[/:?&=]".count))
            if prefix.hasPrefix("^[^:]+://+") { out += "[/:?]" }
        }
        return out
    }

    // MARK: Selectors

    private static let unsupportedSelectorParts = [
        ":-abp-", ":has-text(", ":contains(", ":xpath(", ":matches-css", ":upward(", ":remove(",
        ":style(", ":nth-ancestor(", ":min-text-length(", ":watch-attr(", ":matches-path(",
        ":matches-attr(", ":matches-property(", ":others(", ":if(", ":if-not(", "{", "}", "+js("
    ]

    static func isPlainSelector(_ selector: String) -> Bool {
        guard !selector.isEmpty, selector.count < 500, !selector.hasPrefix("^"),
              selector.unicodeScalars.allSatisfy({ $0.isASCII }) else { return false }
        return !unsupportedSelectorParts.contains { selector.contains($0) }
    }

    static func isASCIIHost(_ host: String) -> Bool {
        !host.isEmpty && host.unicodeScalars.allSatisfy {
            ($0.value >= 97 && $0.value <= 122) || ($0.value >= 48 && $0.value <= 57)
                || $0 == "." || $0 == "-" || ($0.value >= 65 && $0.value <= 90)
        } && !host.hasPrefix(".") && host.contains(".")
    }

    // MARK: WebKit rules

    static func webKitRule(_ rule: ParsedFilters.NetRule, action: String) -> [String: Any] {
        var trigger: [String: Any] = ["url-filter": rule.filter]
        if rule.caseSensitive { trigger["url-filter-is-case-sensitive"] = true }
        if let domains = rule.ifDomain { trigger["if-domain"] = domains.map { $0.lowercased() } }
        if let domains = rule.unlessDomain { trigger["unless-domain"] = domains.map { $0.lowercased() } }
        if let types = rule.types { trigger["resource-type"] = types }
        if let load = rule.loadType { trigger["load-type"] = [load] }
        return ["trigger": trigger, "action": ["type": action]]
    }
}

/// Puts the built-in rules, the downloaded lists and the user's own sites
/// together in the order WebKit needs: blocks, then hiding, then exceptions.
enum RuleBuilder {

    /// WebKit compiles bigger lists, but every page pays for them.
    static let maxRules = 140_000
    static let selectorsPerRule = 250

    static func mainRules(builtInBlocks: [[String: Any]],
                          builtInGeneric: [String],
                          builtInSite: [([String], [String])],
                          filters: [ParsedFilters],
                          customBlocked: [String],
                          essentials: [String]) -> [[String: Any]] {
        var rules = builtInBlocks
        var seen = Set<String>()

        for filter in filters {
            for rule in filter.block where seen.insert(ruleKey(rule)).inserted {
                rules.append(AdFilterParser.webKitRule(rule, action: "block"))
            }
        }
        for host in customBlocked {
            let escaped = host.replacingOccurrences(of: ".", with: "\\.")
            rules.append(["trigger": ["url-filter": "^[^:]+://+([^:/]+\\.)?\(escaped)[:/]"],
                          "action": ["type": "block"]])
        }

        // Element hiding: everyone's generic selectors, in groups.
        var generic = Set(builtInGeneric)
        for filter in filters { generic.formUnion(filter.generic) }
        let sortedGeneric = generic.sorted()
        var cosmetic: [[String: Any]] = []
        for start in stride(from: 0, to: sortedGeneric.count, by: selectorsPerRule) {
            let chunk = sortedGeneric[start..<min(start + selectorsPerRule, sortedGeneric.count)]
            cosmetic.append(["trigger": ["url-filter": ".*"],
                             "action": ["type": "css-display-none", "selector": chunk.joined(separator: ", ")]])
        }
        for (hosts, selectors) in builtInSite {
            cosmetic.append(["trigger": ["url-filter": ".*", "if-domain": hosts.map { "*" + $0 }],
                             "action": ["type": "css-display-none", "selector": selectors.joined(separator: ", ")]])
        }
        for filter in filters {
            for site in filter.site {
                cosmetic.append(["trigger": ["url-filter": ".*", "if-domain": site.domains.map { "*" + $0.lowercased() }],
                                 "action": ["type": "css-display-none", "selector": site.selectors.joined(separator: ", ")]])
            }
        }

        var exceptions: [[String: Any]] = []
        var seenAllow = Set<String>()
        for filter in filters {
            for rule in filter.allow where seenAllow.insert(ruleKey(rule)).inserted {
                exceptions.append(AdFilterParser.webKitRule(rule, action: "ignore-previous-rules"))
            }
        }
        // Never block what the app itself needs, nor the sites the user allowed.
        exceptions.append(["trigger": ["url-filter": ".*", "if-domain": essentials.map { "*" + $0 }],
                           "action": ["type": "ignore-previous-rules"]])

        // Over the limit: drop site-specific hiding first, then network rules.
        let room = maxRules - exceptions.count
        if rules.count + cosmetic.count > room {
            cosmetic = Array(cosmetic.prefix(max(0, room - rules.count)))
        }
        if rules.count > room { rules = Array(rules.prefix(room)) }
        return rules + cosmetic + exceptions
    }

    /// Selectors the user hid with "Hide This Element", per site.
    static func userRules(_ hidden: [String: [String]]) -> [[String: Any]] {
        hidden.sorted { $0.key < $1.key }.compactMap { host, selectors in
            guard !selectors.isEmpty else { return nil }
            return ["trigger": ["url-filter": ".*", "if-domain": ["*" + host]],
                    "action": ["type": "css-display-none", "selector": selectors.joined(separator: ", ")]]
        }
    }

    private static func ruleKey(_ rule: ParsedFilters.NetRule) -> String {
        [rule.filter, rule.ifDomain?.joined(separator: ",") ?? "", rule.unlessDomain?.joined(separator: ",") ?? "",
         rule.types?.joined(separator: ",") ?? "", rule.loadType ?? "", rule.caseSensitive ? "1" : ""].joined(separator: "|")
    }

    /// A stable fingerprint of a rule list, so an unchanged list is never compiled twice.
    static func fingerprint(_ data: Data) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in data { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return String(hash, radix: 16)
    }
}
