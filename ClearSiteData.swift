import Cocoa
import WebKit

enum ClearSiteDataOption: Hashable {
    case cookies
    case localStorage
    case indexedDB
    case webSQL
    case cache
    case serviceWorkers
    case other
    case history
    case permissions

    static let all: [ClearSiteDataOption] = [
        .cookies, .localStorage, .indexedDB, .webSQL, .cache,
        .serviceWorkers, .other, .history, .permissions,
    ]

    var title: String {
        switch self {
        case .cookies: return "Cookies"
        case .localStorage: return "Local storage (localStorage, sessionStorage)"
        case .indexedDB: return "IndexedDB databases"
        case .webSQL: return "Web SQL databases"
        case .cache: return "Caches (disk, memory, fetch)"
        case .serviceWorkers: return "Service workers"
        case .other: return "Other website data"
        case .history: return "Browsing history"
        case .permissions: return "Site permissions (this window)"
        }
    }
}

struct ClearSiteDataSelection {
    let host: String
    let includeSubdomains: Bool
    let options: Set<ClearSiteDataOption>

    var clearsHistory: Bool { options.contains(.history) }
    var clearsPermissions: Bool { options.contains(.permissions) }

    var types: Set<String> {
        var types = Set<String>()
        if options.contains(.cookies) {
            types.insert(WKWebsiteDataTypeCookies)
        }
        if options.contains(.localStorage) {
            types.insert(WKWebsiteDataTypeLocalStorage)
            types.insert(WKWebsiteDataTypeSessionStorage)
        }
        if options.contains(.indexedDB) {
            types.insert(WKWebsiteDataTypeIndexedDBDatabases)
        }
        if options.contains(.webSQL) {
            types.insert(WKWebsiteDataTypeWebSQLDatabases)
        }
        if options.contains(.cache) {
            types.insert(WKWebsiteDataTypeDiskCache)
            types.insert(WKWebsiteDataTypeMemoryCache)
            types.insert(WKWebsiteDataTypeFetchCache)
        }
        if options.contains(.serviceWorkers) {
            types.insert(WKWebsiteDataTypeServiceWorkerRegistrations)
        }
        if options.contains(.other) {
            let known: Set<String> = [
                WKWebsiteDataTypeCookies,
                WKWebsiteDataTypeLocalStorage,
                WKWebsiteDataTypeSessionStorage,
                WKWebsiteDataTypeIndexedDBDatabases,
                WKWebsiteDataTypeWebSQLDatabases,
                WKWebsiteDataTypeDiskCache,
                WKWebsiteDataTypeMemoryCache,
                WKWebsiteDataTypeFetchCache,
                WKWebsiteDataTypeServiceWorkerRegistrations,
            ]
            types.formUnion(WKWebsiteDataStore.allWebsiteDataTypes().subtracting(known))
        }
        return types
    }
}

/// Accepts what a user types to name a host — a bare host, a full URL, or a
/// filter-style `||host^` — without reducing it to the registrable domain.
/// Clearing `fe.haiho.net` must leave `www.haiho.net` and `haiho.net` alone.
func siteHost(from input: String) -> String? {
    var text = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if text.hasPrefix("||") { text.removeFirst(2) }
    text = text.trimmingCharacters(in: CharacterSet(charactersIn: "^"))
    guard !text.isEmpty else { return nil }
    let candidate = text.contains("://") ? text : "https://\(text)"
    guard let host = URL(string: candidate)?.host?.lowercased() else { return nil }
    let trimmed = host.trimmingCharacters(in: CharacterSet(charactersIn: "."))
    guard !trimmed.isEmpty,
          trimmed.rangeOfCharacter(
              from: CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.-").inverted
          ) == nil,
          !trimmed.contains("..") else { return nil }
    return trimmed
}

func hostMatches(_ host: String?, target: String, includeSubdomains: Bool) -> Bool {
    guard let host = host?.lowercased() else { return false }
    let clean = host.trimmingCharacters(in: CharacterSet(charactersIn: "."))
    return clean == target || (includeSubdomains && clean.hasSuffix("." + target))
}

enum ClearSiteDataDialog {
    static func present(defaultHost: String, isPrivate: Bool,
                        profileName: String) -> ClearSiteDataSelection? {
        let alert = NSAlert()
        alert.messageText = "Clear Site Data"
        alert.informativeText = isPrivate
            ? "Deletes the selected data for one host or subdomain. Private windows record no history."
            : "Deletes the selected data for one host or subdomain in the “\(profileName)” profile."
        alert.addButton(withTitle: "Clear")
        alert.addButton(withTitle: "Cancel")

        let width: CGFloat = 380
        let rowHeight: CGFloat = 22
        let options = ClearSiteDataOption.all
        let height = 116 + CGFloat(options.count) * rowHeight + 8
        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))

        let fieldLabel = NSTextField(labelWithString: "Domain or subdomain (for example fe.haiho.net)")
        fieldLabel.font = .systemFont(ofSize: 11)
        fieldLabel.textColor = .secondaryLabelColor
        fieldLabel.frame = NSRect(x: 0, y: height - 18, width: width, height: 16)
        accessory.addSubview(fieldLabel)

        let field = NSTextField(frame: NSRect(x: 0, y: height - 46, width: width, height: 24))
        field.placeholderString = "fe.haiho.net"
        field.stringValue = defaultHost
        accessory.addSubview(field)

        let subdomains = NSButton(checkboxWithTitle: "Include subdomains of this host",
                                  target: nil, action: nil)
        subdomains.frame = NSRect(x: 0, y: height - 70, width: width, height: 18)
        subdomains.state = .off
        accessory.addSubview(subdomains)

        let typesLabel = NSTextField(labelWithString: "Data to clear")
        typesLabel.font = .systemFont(ofSize: 11)
        typesLabel.textColor = .secondaryLabelColor
        typesLabel.frame = NSRect(x: 0, y: height - 94, width: width, height: 16)
        accessory.addSubview(typesLabel)

        var boxes: [(NSButton, ClearSiteDataOption)] = []
        var y = height - 116
        for option in options {
            let box = NSButton(checkboxWithTitle: option.title, target: nil, action: nil)
            box.frame = NSRect(x: 0, y: y, width: width, height: 18)
            box.state = .on
            accessory.addSubview(box)
            boxes.append((box, option))
            y -= rowHeight
        }
        alert.accessoryView = accessory
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        guard let host = siteHost(from: field.stringValue) else {
            if !field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                NSSound.beep()
            }
            return nil
        }
        let selected = Set(boxes.filter { $0.0.state == .on }.map { $0.1 })
        guard !selected.isEmpty else { return nil }
        return ClearSiteDataSelection(host: host,
                                      includeSubdomains: subdomains.state == .on,
                                      options: selected)
    }
}
