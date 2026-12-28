import CoreServices
import Foundation

extension AppInfo {
    public static let uncategorized = "Uncategorized"
    public static let otherApps = "Other Apps"
    public var needsCategory: Bool { category == Self.uncategorized || category == Self.otherApps }
    public var usesAutomaticCategory: Bool {
        id != Confidential.id && (automaticCategory ?? (category == Self.uncategorized))
    }

    public static func classify(_ id: String, _ name: String, declared: String? = nil) -> String {
        CategorySuggestion.resolve(id, name, declared: declared)?.category ?? otherApps
    }
}

public struct CategorySuggestion: Sendable, Equatable {
    public enum Source: Sendable {
        case catalog, declaration, spotlight, name, capabilities, fallback, manual, learned
    }
    public let category: String
    public let source: Source

    public static let standardCategories = Set(catalog.values)
        .union(categories.compactMap { categoryType("public.app-category." + $0) })

    public static func manual(_ label: String) -> Self? {
        let value = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value != AppInfo.uncategorized, value != AppInfo.otherApps else { return nil }
        return Self(category: value, source: .manual)
    }

    public static func lookup(_ id: String, _ name: String, url: URL?) -> Self? {
        guard let url, url.isFileURL, let bundle = Bundle(url: url),
            bundle.bundleIdentifier?.caseInsensitiveCompare(id) == .orderedSame
        else { return resolve(id, name) }
        let declared = bundle.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String
        if let category = declared.flatMap(categoryType) {
            return Self(category: category, source: .declaration)
        }
        let indexed = indexedCategories(url)
        if let match = resolve(id, name, indexed: indexed) { return match }
        // Conflicting metadata should not turn into a guess from a generic file association.
        guard !isWebApp(id.lowercased()), indexed.compactMap(categoryType).isEmpty else { return nil }
        if let original = bundle.infoDictionary?["CFBundleName"] as? String, let match = hint(original) {
            return match
        }
        let types = bundle.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] ?? []
        let schemes = Set(types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }.map { $0.lowercased() })
        if schemes.isSuperset(of: ["http", "https"]) {
            return Self(category: "Browsing", source: .capabilities)
        }
        let docs = bundle.object(forInfoDictionaryKey: "CFBundleDocumentTypes") as? [[String: Any]] ?? []
        let editors = docs.filter { $0["CFBundleTypeRole"] as? String == "Editor" }
        guard !editors.isEmpty, !Task.isCancelled else { return nil }
        let declarations = ["UTExportedTypeDeclarations", "UTImportedTypeDeclarations"].flatMap {
            bundle.object(forInfoDictionaryKey: $0) as? [[String: Any]] ?? []
        }
        return editorSuggestion(editors, declarations: declarations)
    }

    // Follow only types this app explicitly edits. No Launch Services registration or
    // user file lookups. Count duplicate definitions together to detect conflicts.
    private static func editorSuggestion(_ editors: [[String: Any]], declarations: [[String: Any]]) -> Self? {
        var remaining = 8192
        func strings(_ value: Any?) -> [String] {
            let values = (value as? String).map { [$0] } ?? (value as? [String] ?? [])
            remaining -= values.count
            return remaining >= 0 ? values : []
        }
        guard declarations.count <= 2048, editors.count <= 2048 else { return nil }
        let definitions = Dictionary(grouping: declarations) {
            ($0["UTTypeIdentifier"] as? String)?.lowercased() ?? ""
        }
        var pending = Set<String>()
        var visited = Set<String>()
        var groups = Set<String>()
        func extensions(_ values: Any?) {
            for ext in strings(values) {
                if let label = editorCategory("." + ext.lowercased()) { groups.insert(label) }
            }
        }
        func mimeTypes(_ values: Any?) {
            for type in strings(values) where type.utf8.count <= 128 {
                if let category = editorMIME(type.lowercased()) { groups.insert(category) }
            }
        }
        for editor in editors {
            guard !Task.isCancelled, remaining >= 0 else { return nil }
            // Launch Services gives the type list precedence over legacy format keys.
            if let types = editor["LSItemContentTypes"] {
                pending.formUnion(strings(types).map { $0.lowercased() })
            } else {
                extensions(editor["CFBundleTypeExtensions"])
                mimeTypes(editor["CFBundleTypeMIMETypes"])
            }
        }
        while let type = pending.popFirst() {
            guard remaining >= 0, visited.count < 2048, !Task.isCancelled, groups.count <= 1 else { return nil }
            guard !type.isEmpty, visited.insert(type).inserted else { continue }
            if let label = editorCategory(type) { groups.insert(label) }
            // Apps may import shared base types. Their own tags cannot redefine those formats.
            guard !type.hasPrefix("public.") else { continue }
            for definition in definitions[type] ?? [] {
                let tags = definition["UTTypeTagSpecification"] as? [String: Any]
                extensions(tags?["public.filename-extension"])
                mimeTypes(tags?["public.mime-type"])
                for parent in strings(definition["UTTypeConformsTo"]) where !visited.contains(parent.lowercased()) {
                    pending.insert(parent.lowercased())
                }
            }
        }
        guard remaining >= 0, groups.count == 1, let match = groups.first else { return nil }
        return Self(category: match, source: .capabilities)
    }

    // Conservative exact matches. Never inspect files or infer from generic media families.
    private static func editorMIME(_ type: String) -> String? {
        switch type {
        case "text/x-python", "text/x-swift", "text/x-java-source", "text/x-c", "text/x-c++src",
            "text/javascript", "application/javascript", "text/x-rust", "text/x-ruby", "application/x-php":
            "Development"
        case "image/svg+xml", "image/vnd.adobe.photoshop", "image/x-xcf", "image/x-illustrator":
            "Design"
        case "audio/midi", "audio/x-midi", "audio/flac", "audio/wav", "audio/x-wav", "audio/aiff",
            "audio/x-aiff": "Music"
        case "video/mp4", "video/quicktime", "video/webm", "video/x-matroska": "Video"
        case "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
            "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
            "application/vnd.openxmlformats-officedocument.presentationml.presentation",
            "application/vnd.oasis.opendocument.text", "application/vnd.oasis.opendocument.presentation",
            "application/vnd.oasis.opendocument.spreadsheet", "application/pdf", "application/msword",
            "application/vnd.ms-excel", "application/vnd.ms-powerpoint": "Productivity"
        case "application/vnd.sqlite3", "application/x-sqlite3", "application/sql": "Databases"
        default: nil
        }
    }

    // Allow only specific editor formats. Viewers and generic text/data handlers are ambiguous.
    private static func editorCategory(_ type: String) -> String? {
        switch type {
        case "public.source-code", "public.swift-source", "public.c-source", "public.python-script",
            "public.c-plus-plus-source", "public.objective-c-source", "com.apple.xcode.project",
            "public.java-source", "public.ruby-script", "public.php-script", "com.apple.xcode.workspace",
            ".swift", ".xcodeproj", ".xcworkspace", ".playground", ".py", ".cpp", ".java", ".rs", ".go", ".kt",
            ".tsx", ".jsx", ".csproj", ".dart", ".rb", ".php":
            "Development"
        case "public.image", "public.svg-image", "com.adobe.photoshop-image", ".svg", ".psd", ".sketch",
            ".ai", ".afdesign", ".xcf": "Design"
        case "public.audio", "public.midi-audio", ".mid", ".midi", ".flac", ".wav", ".aiff", ".band",
            ".logicx", ".als": "Music"
        case "public.movie", "public.video", ".mov", ".mp4", ".mkv", ".fcpxml", ".prproj": "Video"
        case "public.spreadsheet", "public.presentation", "com.adobe.pdf", ".docx", ".xlsx", ".pptx",
            ".odt", ".ods", ".odp", ".pages", ".numbers", ".ppt", ".xls":
            "Productivity"
        case "public.database", "public.sqlite3", ".sqlite", ".sqlite3", ".sql", ".duckdb": "Databases"
        default: nil
        }
    }

    public static func automatic(_ app: AppInfo, url: URL?) -> Self? {
        guard app.usesAutomaticCategory else { return nil }
        if let match = lookup(app.id, app.name, url: url) {
            if !app.needsCategory && match.source != .declaration && match.source != .spotlight { return nil }
            return match.category == app.category ? nil : match
        }
        return app.category == AppInfo.uncategorized ? Self(category: AppInfo.otherApps, source: .fallback) : nil
    }

    static func resolve(_ id: String, _ name: String, declared: String? = nil, indexed: [String] = []) -> Self? {
        if let category = declared.flatMap(categoryType) { return Self(category: category, source: .declaration) }
        let matches = Set(indexed.compactMap(categoryType))
        if matches.count == 1, let category = matches.first { return Self(category: category, source: .spotlight) }
        guard matches.isEmpty else { return nil }
        if let match = known(id) { return match }
        if let match = executable(id, name) { return match }
        return hint(name)
    }

    // Compatibility layers can put the Windows filename in either field. Never infer
    // a game just from a Wine host, an arbitrary executable, or a bottle name.
    private static func executable(_ id: String, _ name: String) -> Self? {
        let key = id.lowercased()
        let display = name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard
            key.hasSuffix(".exe") || display.hasSuffix(".exe") || key.hasPrefix("com.codeweavers.crossover.")
                || key.hasPrefix("org.winehq.")
        else { return nil }
        func match(_ file: String) -> String? {
            switch file {
            case "steam.exe", "steamwebhelper.exe", "steamservice.exe", "epicgameslauncher.exe",
                "goggalaxy.exe", "galaxyclient.exe", "battle.net.exe", "eaapp.exe", "eadesktop.exe",
                "ubisoftconnect.exe", "steamclient.exe", "rockstargameslauncher.exe",
                "darksouls.exe", "darksoulsii.exe", "darksoulsiii.exe", "darksoulsremastered.exe",
                "eldenring.exe", "sekiro.exe", "bg3.exe", "bg3_dx11.exe", "witcher3.exe", "skyrimse.exe",
                "gta5.exe", "rdr2.exe", "cyberpunk2077.exe", "cs2.exe", "dota2.exe", "hades.exe",
                "fallout4.exe", "stardew valley.exe", "terraria.exe", "rocketleague.exe":
                return "Games"
            case "winword.exe", "excel.exe", "powerpnt.exe", "onenote.exe": return "Productivity"
            case "outlook.exe", "discord.exe": return "Communication"
            case "devenv.exe", "notepad++.exe", "code.exe": return "Development"
            case "msedge.exe", "chrome.exe", "firefox.exe": return "Browsing"
            default: return nil
            }
        }
        let labels = Set([key, display].compactMap(match))
        guard labels.count == 1, let label = labels.first else { return nil }
        return Self(category: label, source: .catalog)
    }

    private static func indexedCategories(_ url: URL) -> [String] {
        guard let item = MDItemCreateWithURL(nil, url as CFURL) else { return [] }
        return [kMDItemApplicationCategories, "kMDItemAppStoreCategoryType" as CFString].flatMap {
            key -> [String] in
            let value = MDItemCopyAttribute(item, key)
            if let type = value as? String { return [type] }
            return value as? [String] ?? []
        }
    }

    private static func categoryType(_ raw: String) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let prefix = "public.app-category."
        guard value.hasPrefix(prefix) else { return nil }
        let key = String(value.dropFirst(prefix.count))
        if key == "developer-tools" { return "Development" }
        if key == "games" || gameTypes.contains(key) { return "Games" }
        guard categories.contains(key) else { return nil }
        return key.replacingOccurrences(of: "-", with: " ").capitalized
    }

    private static let categories: Set<String> = [
        "business", "education", "entertainment", "finance", "food-and-drink", "graphics-design",
        "healthcare-fitness", "lifestyle", "medical", "music", "news", "photo-video", "productivity",
        "reference", "social-networking", "sports", "travel", "utilities", "video", "weather",
    ]
    private static let gameTypes: Set<String> = [
        "action-games", "adventure-games", "arcade-games", "board-games", "card-games", "casino-games",
        "dice-games", "educational-games", "family-games", "kids-games", "music-games", "puzzle-games",
        "racing-games", "role-playing-games", "simulation-games", "sports-games", "strategy-games",
        "trivia-games", "word-games",
    ]

    private static func productName(_ name: String) -> String {
        // Some installers append the release number to the display name (e.g. "Tool-4.2.1").
        // Only remove a complete numeric suffix, never words from a longer app name.
        var key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if key.hasSuffix(".app") { key.removeLast(4) }
        if ["dota 2", "baldur’s gate 3", "cyberpunk 2077", "the witcher 3", "counter-strike 2"].contains(key) {
            return key
        }
        if let separator = key.lastIndex(where: { $0 == " " || $0 == "-" }) {
            var version = key[key.index(after: separator)...]
            if version.first == "v" { version = version.dropFirst() }
            let parts = version.split(separator: ".", omittingEmptySubsequences: false)
            if (1...4).contains(parts.count),
                parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } })
            {
                key = String(key[..<separator])
            }
        }
        return key
    }

    static func family(_ app: AppInfo) -> String? {
        let id = app.id.lowercased()
        guard !app.ignored, app.id != Confidential.id, !isWebApp(id), !id.hasPrefix("org.winehq."),
            !id.hasPrefix("com.codeweavers.crossover."), !id.hasSuffix(".exe")
        else { return nil }
        var name = productName(app.name)
        for suffix in [
            " technology preview", " developer edition", " early access", " public beta", " release candidate",
            " insider", " insiders", " stable", " nightly", " preview", " canary", " beta", " alpha", " eap",
        ] {
            guard name.hasSuffix(suffix) else { continue }
            name.removeLast(suffix.count)
            name = productName(name.trimmingCharacters(in: CharacterSet(charactersIn: " -")))
            break
        }
        let namespace = id.split(separator: ".")
        guard name.count >= 4, namespace.count >= 3,
            ![
                "helper", "update", "updater", "launcher", "installer", "browser", "settings", "editor", "server",
                "client", "service", "manager", "agent", "utility", "console", "monitor", "viewer", "application",
                "player",
            ].contains(name)
        else { return nil }
        let depth = ["co", "com", "org", "net", "edu"].contains(namespace[1]) && namespace[0].count == 2 ? 3 : 2
        guard namespace.count > depth else { return nil }
        return namespace.prefix(depth).joined(separator: ".") + "/" + name
    }

    public static func learnedSuggestions(for candidates: [AppInfo], from apps: [AppInfo]) -> [String: Self] {
        var labels = [String: Set<String>]()
        for app in apps where app.automaticCategory == false && !app.needsCategory {
            if let key = family(app) { labels[key, default: []].insert(app.category) }
        }
        var matches = [String: Self]()
        for app in candidates where app.needsCategory {
            if let key = family(app), let set = labels[key], set.count == 1, let category = set.first {
                matches[app.id] = Self(category: category, source: .learned)
            }
        }
        return matches
    }

    private static func hint(_ name: String) -> Self? {
        let category: String
        let key = productName(name)
        switch key {
        case "chatgpt", "claude", "codex", "perplexity", "ollama", "lm studio", "gemini", "copilot",
            "microsoft copilot":
            category = "AI"
        case "slack", "discord", "whatsapp", "telegram", "signal", "messenger", "spark mail", "airmail":
            category = "Communication"
        case "firefox", "safari", "vivaldi", "opera", "opera gx", "zen browser", "brave", "duckduckgo":
            category = "Browsing"
        case "youtube", "netflix", "prime video", "disney+", "twitch", "apple tv": category = "Entertainment"
        case "spotify", "apple music", "deezer", "tidal", "youtube music", "garageband": category = "Music"
        case "docker desktop", "orbstack", "tailscale", "openvpn connect", "wireguard", "teamviewer", "anydesk":
            category = "Infrastructure"
        case "github", "gitlab", "postman", "insomnia", "cursor", "windsurf", "xcode", "iterm2", "intellij idea",
            "pycharm", "webstorm", "sublime merge", "gitkraken", "xcode-beta":
            category = "Development"
        case "dbeaver", "tableplus", "datagrip", "mongodb compass": category = "Databases"
        case "figma", "figjam", "canva", "blender", "inkscape", "pixelmator pro": category = "Design"
        case "1password", "bitwarden", "raycast", "alfred", "dropbox", "onedrive", "google drive",
            "bettertouchtool":
            category = "Utilities"
        case "notion", "obsidian", "todoist", "asana", "trello", "google docs", "google sheets", "google slides",
            "google calendar", "google agenda", "microsoft onenote", "clickup", "evernote", "libreoffice":
            category = "Productivity"
        case "visual studio code", "android studio", "sublime text", "github desktop": category = "Development"
        case "google chrome", "mozilla firefox", "microsoft edge", "brave browser", "tor browser", "web browser":
            category = "Browsing"
        case "microsoft teams", "zoom workplace", "google meet": category = "Meetings"
        case "microsoft outlook", "mozilla thunderbird", "telegram desktop": category = "Communication"
        case "microsoft excel", "microsoft word", "microsoft powerpoint": category = "Productivity"
        case "adobe illustrator", "adobe photoshop", "affinity designer": category = "Design"
        case "vlc media player", "quicktime player", "vlc", "iina", "mpv", "infuse", "handbrake",
            "final cut pro", "davinci resolve", "davinci resolve studio", "obs studio", "obs",
            "adobe premiere pro", "adobe after effects", "capcut", "screenflow", "kdenlive", "shotcut",
            "camtasia", "elmedia player", "filmora", "imovie":
            category = "Video"
        case "soapui", "readyapi", "packetsender", "packet sender", "jaspersoft studio", "bruno", "httpie",
            "hoppscotch", "paw", "rapidapi", "proxyman", "charles proxy",
            "git tower", "sourcetree", "gitup", "gitfox", "github copilot", "visual studio",
            "vscodium", "zed", "zed preview", "atom editor", "bbedit", "eclipse", "eclipse ide", "netbeans",
            "apache netbeans", "emacs", "macvim", "neovide", "devutils", "jetbrains toolbox",
            "rider", "rubymine", "clion", "goland", "phpstorm", "rustrover", "android emulator",
            "ghostty", "alacritty", "wezterm", "iterm", "warp terminal", "hyper terminal", "unity hub",
            "godot", "godot engine", "unreal editor", "arduino ide", "unity editor", "flutterflow",
            "rstudio", "positron", "matlab", "jupyterlab", "anaconda-navigator", "anaconda navigator":
            category = "Development"
        case "studio 3t", "robo 3t", "robomongo", "sequel ace", "sequel pro", "postico", "postgres",
            "mysql workbench", "beekeeper studio", "db browser for sqlite", "sqlitebrowser",
            "dbngin", "redis insight", "redisinsight", "dbeaver community", "dbeaver enterprise",
            "azure data studio", "sqlpro studio", "navicat premium", "pgadmin", "querious", "dbgate":
            category = "Databases"
        case "xquartz", "crossover", "winebottler", "whisky", "virtualbox", "parallels desktop", "vmware fusion",
            "utm",
            "podman desktop", "rancher desktop", "kubernetes lens", "viscosity", "tunnelblick", "nordvpn",
            "proton vpn", "expressvpn", "surfshark", "mullvad vpn", "zerotier", "forticlient", "globalprotect",
            "cisco secure client", "cloudflare warp", "windows app", "microsoft remote desktop", "rustdesk",
            "realvnc viewer", "termius", "royal tsx", "remotix":
            category = "Infrastructure"
        case "grammarly desktop", "grammarly", "languagetool", "deepl", "deepl translate", "scrivener",
            "typora", "ia writer", "ulysses", "drafts", "omnifocus", "things", "ticktick", "logseq", "joplin",
            "craft docs", "notion calendar", "fantastical", "calendly", "readdle pdf expert", "pdf expert",
            "adobe acrobat", "adobe acrobat reader", "acrobat reader", "onlyoffice", "onlyoffice desktop editors",
            "openoffice", "microsoft to do", "google forms", "google keep", "google apresentações",
            "google documentos", "google planilhas", "jira", "monday.com", "basecamp", "miro", "airtable",
            "confluence", "roam research", "zotero", "notion mail", "freeform":
            category = "Productivity"
        case "gmail", "google chat", "fastmail", "proton mail", "proton mail bridge", "outlook", "superhuman",
            "spark desktop", "hey mail", "thunderbird", "whatsapp beta", "whatsapp web", "discord canary",
            "discord ptb", "mattermost", "rocketchat", "rocket.chat", "wechat", "viber", "facebook messenger",
            "element messenger", "zulip", "beeper", "ferdium", "rambox", "line messenger":
            category = "Communication"
        case "zoom.us", "webex", "cisco webex", "webex meetings", "gotomeeting", "skype", "facetime",
            "around video", "whereby", "jitsi meet":
            category = "Meetings"
        case "arc browser", "chrome canary", "chromium", "ungoogled chromium", "librewolf", "waterfox",
            "floorp", "orion browser", "safari technology preview", "firefox developer edition", "firefox nightly",
            "brave browser nightly", "microsoft edge beta", "google chrome beta":
            category = "Browsing"
        case "chatbox", "jan ai", "gpt4all", "msty", "open webui", "google gemini", "google ai studio",
            "notebooklm", "grok", "deepseek", "poe", "claude desktop":
            category = "AI"
        case "gimp", "krita", "affinity photo", "affinity publisher", "adobe indesign", "adobe xd",
            "adobe illustrator cc", "adobe photoshop cc", "adobe fresco", "coreldraw", "sketchup", "sketchup pro",
            "autocad", "freecad", "rhino", "framer", "balsamiq wireframes", "penpot", "vectornator", "lunacy":
            category = "Design"
        case "adobe lightroom", "adobe lightroom classic", "adobe bridge", "capture one", "darktable",
            "rawtherapee", "icsee", "photo booth", "luminar neo":
            category = "Photo Video"
        case "audacity", "logic pro", "ableton live", "reaper", "fl studio", "pro tools", "musescore",
            "plexamp", "soundcloud", "amazon music", "qobuz", "bandcamp", "voicemod", "rekordbox":
            category = "Music"
        case "dark souls", "dark souls ii", "dark souls iii", "dark souls™ ii", "dark souls™ iii",
            "dark souls™ ii: scholar of the first sin", "dark souls ii: scholar of the first sin",
            "elden ring", "elden ring™", "baldur’s gate 3", "cyberpunk 2077", "stardew valley", "terraria",
            "the witcher 3", "hades", "dota 2", "counter-strike 2", "minecraft", "roblox player":
            category = "Games"
        case "steam", "epic games launcher", "gog galaxy", "battle.net", "minecraft launcher", "roblox",
            "openmw", "geforce now", "ea app", "playcover":
            category = "Games"
        case "plex", "hulu", "crunchyroll", "globoplay", "disney plus", "amazon prime video",
            "apple podcasts", "stremio":
            category = "Entertainment"
        case "instagram", "facebook", "reddit", "linkedin", "bluesky", "mastodon", "threads", "pinterest",
            "tiktok":
            category = "Social Networking"
        case "google maps", "google earth", "google earth pro", "waze": category = "Travel"
        case "kindle", "calibre", "wikipedia", "dash documentation": category = "Reference"
        case "khan academy", "duolingo", "coursera", "anki", "moodle": category = "Education"
        case "paypal", "ynab", "quickbooks", "quicken", "moneywiz", "tradingview": category = "Finance"
        case "wireshark", "filezilla", "cyberduck", "transmit", "forklift", "appcleaner", "cleanmymac",
            "cleanmymac x", "bartender", "bartender settings", "istat menus", "alfred preferences", "aldente",
            "betterdisplay", "the unarchiver", "keka", "daisydisk", "karabiner-elements", "karabiner-eventviewer",
            "rectangle pro", "cleanshot x", "shottr", "snagit", "logi options+", "elgato stream deck",
            "macs fan control", "keepassxc", "lastpass", "dashlane", "proton pass", "syncthing", "box drive",
            "icloud drive", "balenaetcher", "motrix", "qbittorrent", "transmission":
            category = "Utilities"
        default: return nil
        }
        return Self(category: category, source: .name)
    }

    private static func isWebApp(_ key: String) -> Bool {
        key.hasPrefix("com.google.chrome.app.") || key.hasPrefix("com.apple.safari.webapp.")
            || key.hasPrefix("com.microsoft.edgemac.app.") || key.hasPrefix("com.brave.browser.app.")
    }

    private static func known(_ id: String) -> Self? {
        let key = id.lowercased()
        if let category = catalog[key] { return Self(category: category, source: .catalog) }
        if isWebApp(key) { return nil }
        if let match = families.first(where: { key.hasPrefix($0.prefix) && key.count > $0.prefix.count }) {
            return Self(category: match.category, source: .catalog)
        }
        return nil
    }

    // Require the namespace separator so unrelated identifiers cannot match a partial product name.
    private static let families: [(prefix: String, category: String)] = [
        ("com.jetbrains.datagrip.", "Databases"), ("com.jetbrains.", "Development"),
        ("com.google.android.studio.", "Development"),
        ("com.apple.dt.", "Development"), ("com.microsoft.vscode.", "Development"),
        ("com.adobe.photoshop.", "Design"), ("com.adobe.illustrator.", "Design"),
        ("com.adobe.premierepro.", "Video"), ("com.adobe.aftereffects.", "Video"),
        ("com.valvesoftware.steam.", "Games"), ("com.unity3d.", "Development"),
        ("com.parallels.", "Infrastructure"), ("com.vmware.", "Infrastructure"),
        ("com.ableton.live.", "Music"), ("com.adobe.lightroom.", "Photo Video"),
        ("org.libreoffice.", "Productivity"), ("com.apple.iwork.", "Productivity"),
        ("com.microsoft.vscodeinsiders.", "Development"),
        ("com.adobe.indesign.", "Design"), ("com.adobe.bridge.", "Photo Video"),
        ("com.adobe.mediaencoder.", "Video"), ("com.adobe.audition.", "Music"),
        ("com.adobe.lightroomclassic.", "Photo Video"), ("com.adobe.animate.", "Design"),
        ("org.eclipse.epp.package.", "Development"), ("com.autodesk.autocad.", "Design"),
        ("com.ableton.live-suite.", "Music"), ("com.navicat.navicatpremium.", "Databases"),
        ("com.apple.finalcut.", "Video"), ("com.microsoft.rdc.macos.", "Infrastructure"),
    ]

    private static let catalog: [String: String] = {
        let groups: [String: [String]] = [
            "Development": [
                "com.packetsender.desktop", "com.jaspersoft.studio.rcp.product", "com.usebruno.app",
                "com.apple.developer", "com.apple.sf-symbols", "com.apple.configurator.ui",
                "com.microsoft.visual-studio-for-mac", "org.eclipse.eclipse", "org.eclipse.platform.ide",
                "com.macromates.textmate", "org.vim.macvim", "org.gnu.emacs", "com.neovide.neovide",
                "com.sublimetext.2", "com.github.wezterm", "com.sourcetreeapp.sourcetree", "com.fournova.tower2",
                "com.github.gitahead", "com.git-tower.tower3", "com.danpristupov.fork", "co.zeit.hyper",
                "cc.arduino.arduinoide", "org.godotengine.godot", "com.jetbrains.kotlin", "org.python.idle",
                "com.postdottechnologies.mac", "com.kapeli.dashdoc", "app.devutils.devutils",
                "com.exafunction.windsurf", "com.github.atom", "com.apple.swiftplaygrounds",
                "com.apple.dt.instruments",
                "com.sublimemerge", "com.unity3d.unityhub", "com.barebones.bbedit",
                "com.panic.coda2", "com.microsoft.visual-studio-code", "com.jetbrains.toolbox",
                "com.googlecode.iterm",
                "com.apple.dt.xcode", "com.apple.terminal", "com.apple.iphonesimulator", "com.apple.scripteditor2",
                "com.microsoft.vscode", "com.microsoft.vscodeinsiders", "com.vscodium", "com.googlecode.iterm2",
                "com.todesktop.230313mzl4w4u92", "com.google.android.studio", "com.sublimetext.3",
                "com.sublimetext.4", "dev.zed.zed", "dev.zed.zed-preview", "com.panic.nova",
                "com.github.githubclient",
                "com.postmanlabs.mac", "com.insomnia.app", "com.mitchellh.ghostty", "dev.warp.warp-stable",
                "org.alacritty", "net.kovidgoyal.kitty", "com.github.wez.wezterm", "com.axosoft.gitkraken",
                "com.torusknot.sourcetreenotmas", "com.fournova.tower3", "com.microsoft.visual-studio",
                "com.rstudio.desktop", "org.r-project.r", "com.charlesproxy.charles", "com.proxyman.nss",
            ],
            "Browsing": [
                "org.mozilla.firefoxbeta", "io.gitlab.librewolf-community", "io.gitlab.zephray.librewolf",
                "net.waterfox.waterfox", "com.kagi.kagimacos.rc", "com.operasoftware.operanext",
                "ai.perplexity.comet", "com.openai.atlas",
                "com.apple.safari", "com.apple.safaritechnologypreview", "com.google.chrome",
                "com.google.chrome.beta", "com.google.chrome.dev", "com.google.chrome.canary",
                "org.chromium.chromium",
                "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly",
                "org.mozilla.torbrowser",
                "com.brave.browser", "com.brave.browser.beta", "com.brave.browser.nightly",
                "company.thebrowser.browser",
                "company.thebrowser.dia", "com.microsoft.edgemac", "com.microsoft.edgemac.beta",
                "com.microsoft.edgemac.dev",
                "com.microsoft.edgemac.canary", "com.vivaldi.vivaldi", "com.operasoftware.opera",
                "com.operasoftware.operagx",
                "com.duckduckgo.macos.browser", "com.kagi.kagimacos", "app.zen-browser.zen",
            ],
            "Communication": [
                "com.tencent.xinwechat", "com.viber.osx", "org.zulip.zulip-electron", "com.rocket.chat",
                "com.apple.messages", "com.readdle.smartemail", "com.franz5", "com.ferdium.ferdium",
                "com.mailplaneapp.mailplane3", "com.postbox-inc.postbox", "com.superhuman.electron",
                "com.electron.beep", "com.microsoft.lync",
                "com.tinyspeck.slackmacgap", "com.apple.mail", "com.apple.ichat", "com.apple.mobilesms",
                "com.apple.mobilephone", "com.hnc.discord",
                "com.hnc.discordptb", "com.hnc.discordcanary", "net.whatsapp.whatsapp",
                "net.whatsapp.whatsapp.desktop",
                "org.telegram.desktop", "ru.keepcoder.telegram", "org.whispersystems.signal-desktop",
                "com.microsoft.outlook", "org.mozilla.thunderbird", "com.readdle.smartemail-macos",
                "com.facebook.archon", "com.microsoft.skypeforbusiness", "com.mattermost.desktop",
            ],
            "AI": [
                "io.gpt4all.gpt4all", "com.microsoft.copilot", "ai.msty.app",
                "com.openai.chat", "com.openai.codex", "com.anthropic.claudefordesktop", "com.ollama.ollama",
                "com.apple.siri.launcher", "com.apple.campo",
                "ai.perplexity.mac", "ai.elementlabs.lmstudio",
            ],
            "Design": [
                "org.kde.krita", "org.freecad.freecad", "com.seriflabs.affinitypublisher",
                "com.seriflabs.affinitypublisher2", "com.adobe.fresco", "com.adobe.animate",
                "com.adobe.dreamweaver", "com.omnigroup.omnigraffle7", "com.sketch.sketch",
                "com.balsamiq.wireframes",
                "com.figma.desktop", "com.bohemiancoding.sketch3", "com.adobe.photoshop", "com.adobe.illustrator",
                "com.adobe.indesign", "com.adobe.xd", "com.seriflabs.affinitydesigner",
                "com.seriflabs.affinitydesigner2",
                "com.seriflabs.affinityphoto", "com.seriflabs.affinityphoto2", "com.pixelmatorteam.pixelmator.x",
                "org.inkscape.inkscape", "org.blenderfoundation.blender", "org.gimp.gimp", "com.canva.canvaeditor",
            ],
            "Meetings": [
                "com.cisco.webex", "com.cisco.webexmeetings", "com.logmein.gotomeeting", "org.jitsi.jitsi-meet",
                "us.zoom.xos", "com.microsoft.teams", "com.microsoft.teams2", "com.apple.facetime",
                "com.cisco.webexmeetingsapp", "com.cisco.webex2", "com.skype.skype",
            ],
            "System": [
                "com.apple.usernotificationcenter", "com.apple.securityagent", "com.apple.accessibilityuiserver",
                "com.apple.notificationcenterui", "com.apple.coreauthui", "com.apple.systemuiserver",
                "com.apple.systemevents", "com.apple.installer", "com.apple.archiveutility",
                "com.apple.softwareupdate", "com.apple.expandinwindow", "com.apple.screencaptureui",
                "com.apple.print.printcenter", "com.apple.diagnostics", "com.apple.diskimagemounter",
                "com.apple.networkutility", "com.apple.wirelessdiagnostics", "com.apple.bluetoothsetupassistant",
                "com.apple.finder", "com.apple.systempreferences", "com.apple.activitymonitor",
                "com.apple.appstore", "com.apple.diskutility", "com.apple.console", "com.apple.systemprofiler",
                "com.apple.audio.audiomidisetup", "com.apple.keychainaccess", "com.apple.passwords",
                "com.apple.bluetoothfileexchange", "com.apple.fontbook",
                "com.apple.airport.airportutility", "com.apple.voiceoverutility", "com.apple.printcenter",
                "com.apple.migrateassistant", "com.apple.colorsyncutility", "com.apple.exposelauncher",
                "com.apple.screencontinuity", "com.apple.apps.launcher", "com.apple.backup.launcher",
            ],
            "Infrastructure": [
                "com.codeweavers.crossover", "com.viscosityvpn.viscosity", "net.tunnelblick.tunnelblick",
                "com.nordvpn.macos", "com.nordvpn.macos.iap", "ch.protonvpn.mac", "com.mullvad.vpn",
                "com.cloudflare.1dot1dot1dot1.macos", "com.paloaltonetworks.globalprotect.client",
                "com.fortinet.forticlient", "com.cisco.anyconnect.gui", "com.cisco.secureclient.gui",
                "com.electron.rancherdesktop", "com.rancherdesktop.app", "com.realvnc.vncviewer",
                "com.apple.remotedesktopclient", "com.carriez.rustdesk", "com.termius-dmg.mac",
                "com.utmapp.utm-se", "com.isaacmarovitz.whisky", "org.macosforge.xquartz.x11",
                "com.docker.docker", "dev.kdrag0n.macos.orbstack", "com.vmware.fusion",
                "com.parallels.desktop.console",
                "org.virtualbox.app.virtualbox", "com.utmapp.utm", "com.apple.screensharing",
                "com.microsoft.rdc.macos",
                "com.tailscale.ipn.macos", "com.wireguard.macos", "com.teamviewer.teamviewer",
                "com.anydesk.anydesk",
                "io.podman_desktop.podman_desktop", "com.apple.remotedesktop",
            ],
            "Databases": [
                "com.3tsoftwarelabs.robo3t", "com.robomongo.robomongo", "com.electron.beekeeper-studio",
                "com.oracle.workbench.mysqlworkbench", "com.mysql.workbench", "com.postgresapp.postgres",
                "org.sqlitebrowser.sqlitebrowser", "com.microsoft.azuredatastudio", "com.redisinsight.desktop",
                "com.dbeaver.app.ce", "com.navicat.navicatpremium", "com.hankinsoft.osx.sqlprostudio",
                "com.tinyapp.tableplus", "org.jkiss.dbeaver.core.product", "com.sequelpro.sequelpro",
                "com.sequel-ace.sequel-ace", "com.postico.postico", "at.eggerapps.postico",
                "at.eggerapps.postico2",
                "com.mongodb.compass", "com.jetbrains.datagrip", "com.redis.redisinsight",
                "org.postgresql.pgadmin4",
            ],
            "Productivity": [
                "com.grammarly.projectllama", "com.deeplmac.deeplmac", "net.sourceforge.skim-app.skim",
                "net.cozic.joplin-desktop", "org.zotero.zotero", "com.literatureandlatte.scrivener3",
                "abnerworks.typora", "pro.writer.mac", "com.soulmen.ulysses3", "com.ticktick.task.mac",
                "com.omnigroup.omnifocus3", "com.omnigroup.omniplan4", "com.readdle.pdfexpert-mac-setapp",
                "com.adobe.acrobat.reader", "com.adobe.acrobat.pro.dc", "com.onlyoffice.desktopeditors",
                "org.openoffice.script", "com.electron.realtimeboard", "com.atlassian.jira.mac",
                "com.trello.mac", "com.asana.app", "com.clickup.desktop-app", "com.readdle.calendar",
                "com.microsoft.office.outlook", "com.flexibits.fantastical2.mac.helper",
                "com.agiletortoise.drafts-osx",
                "com.apple.notes", "com.apple.reminders", "com.apple.ical", "com.apple.iwork.pages",
                "com.apple.iwork.numbers", "com.apple.iwork.keynote", "com.apple.freeform", "com.apple.textedit",
                "com.apple.addressbook", "com.apple.stickies", "com.apple.preview", "com.apple.shortcuts",
                "com.apple.journal",
                "com.microsoft.word", "com.microsoft.excel", "com.microsoft.powerpoint",
                "com.microsoft.onenote.mac",
                "com.microsoft.todo.mac", "org.libreoffice.script", "notion.id", "notion.calendar", "md.obsidian",
                "com.evernote.evernote", "com.culturedcode.thingsmac", "com.todoist.mac.todoist", "com.linear",
                "net.shinyfrog.bear", "com.flexibits.fantastical2.mac", "com.adobe.reader",
                "com.adobe.acrobat.pro",
                "com.omnigroup.omnifocus4", "com.logseq.logseq", "com.readdle.pdfexpert-mac",
            ],
            "Utilities": [
                "org.keepassxc.keepassxc", "com.lastpass.lastpass", "com.dashlane.dashlanephonefinal",
                "com.macpaw.cleanmymac-mas", "com.macpaw.cleanmymac-setapp", "net.freemacsoft.appcleaner",
                "com.surteesstudios.bartender", "com.surteesstudios.bartender-setapp",
                "com.hegenberg.bettertouchtool-setapp", "org.pqrs.karabiner.karabiner-elements.settings",
                "org.pqrs.karabiner.karabiner-eventviewer", "com.binaryfruit.drivedx",
                "com.daisydiskapp.daisydiskstandalone", "com.xnipapp.xnip", "pl.maketheweb.cleanshotx",
                "cc.ffitch.shottr", "com.getdropbox.dropbox", "com.box.desktop", "com.elgato.streamdeck",
                "com.logitech.logioptionsplus", "org.m0k.transmission", "org.qbittorrent.qbittorrent",
                "com.knollsoft.hookshot", "pro.betterdisplay.betterdisplay", "com.titanium.onyx",
                "com.peterborgapps.lingonx", "com.sindresorhus.pure-paste", "com.sindresorhus.actions",
                "com.jordanbaird.ice",
                "com.bjango.istatmenus", "com.macpaw.cleanmymac4", "com.bresink.system-toolkit",
                "com.objective-see.lulu",
                "com.apptorium.sideNotes", "com.runningwithcrayons.alfred-preferences",
                "com.contextsformac.contexts",
                "com.binarynights.forklift", "org.filezilla-project.filezilla", "com.wireshark.wireshark",
                "com.apple.calculator", "com.apple.tips", "com.apple.clock", "com.apple.helpviewer",
                "com.apple.grapher",
                "com.apple.image_capture", "com.apple.automator", "com.apple.digitalcolormeter",
                "com.apple.magnifier", "com.apple.screenshot.launcher",
                "com.raycast.macos", "com.runningwithcrayons.alfred", "com.1password.1password",
                "com.agilebits.onepassword7", "com.bitwarden.desktop", "com.dropbox.dropbox",
                "com.google.drivefs", "com.microsoft.onedrive", "com.knollsoft.rectangle",
                "com.hegenberg.bettertouchtool",
                "com.macpaw.site.theunarchiver", "com.aone.keka", "com.panic.transmit", "ch.sudo.cyberduck",
            ],
            "Music": [
                "com.cockos.reaper", "com.avid.protools", "com.image-line.flstudio", "org.musescore.musescore",
                "com.plexamp.plexamp", "com.apple.audio.logicpro", "com.apple.mainstage3",
                "com.apple.music", "com.apple.garageband10", "com.apple.logic10", "com.spotify.client",
                "org.audacityteam.audacity", "com.ableton.live", "com.apple.voicememos",
            ],
            "Video": [
                "com.lemon.lvoverseas", "org.mplayerosxextended.application", "io.mpv", "org.shotcut.shotcut",
                "org.kde.kdenlive", "net.telestream.screenflow10", "com.apple.compressor", "com.apple.motionapp",
                "com.apple.quicktimeplayerx", "org.videolan.vlc", "com.colliderli.iina", "com.apple.finalcut",
                "com.apple.imovieapp", "com.blackmagic-design.davinciresolve", "com.obsproject.obs-studio",
                "fr.handbrake.handbrake", "com.adobe.premierepro", "com.adobe.aftereffects",
            ],
            "Photo Video": [
                "com.adobe.lightroomcc", "com.adobe.bridge", "org.darktable.darktable",
                "com.captureone.captureone16", "com.xm.csee",
                "com.apple.photos", "com.apple.generativeplaygroundapp", "com.apple.photobooth",
                "com.adobe.lightroomclassiccc7",
            ],
            "Entertainment": ["com.apple.tv", "com.apple.podcasts", "tv.plex.desktop", "com.plexapp.plex"],
            "Games": [
                "com.blizzard.battle.net", "com.mojang.minecraftlauncher", "com.gog.galaxy",
                "com.modding-openmw.umo", "org.openmw.openmw", "com.nvidia.geforcenow", "com.ea.mac.eaapp",
                "com.apple.chess", "com.apple.games", "com.valvesoftware.steam", "com.epicgames.epicgameslauncher",
                "com.roblox.robloxplayer",
            ],
            "Reference": [
                "net.kovidgoyal.calibre", "com.apple.ibooksx", "com.apple.dictionary", "com.amazon.kindle",
            ],
            "Travel": [
                "com.google.earthplus", "com.google.earth", "com.apple.maps", "com.apple.findmy",
            ],
            "Finance": ["com.apple.stocks"],
            "Lifestyle": ["com.apple.home"],
            "Weather": ["com.apple.weather"],
            "Education": ["net.ankiweb.dtop", "com.apple.classroom"],
            "News": ["com.apple.news"],
        ]
        return Dictionary(
            uniqueKeysWithValues: groups.flatMap { category, ids in
                ids.map { ($0.lowercased(), category) }
            })
    }()
}

/// Snapshot of the apps visible when review begins. Each app contributes once, even with many sessions.
public struct CategoryReview: Sendable, Identifiable {
    public let id = UUID()
    public let mode: TrackingMode
    public let apps: [AppInfo]
    public let seconds: [String: Double]
    public var candidates: [AppInfo] {
        apps.filter { $0.needsCategory && $0.usesAutomaticCategory }
    }

    public init(mode: TrackingMode, apps: [AppInfo], seconds: [String: Double]) {
        self.mode = mode
        self.apps = apps
        self.seconds = seconds
    }

    public struct Coverage: Sendable {
        public let count: Int
        public let timeShare: Double?
    }

    public func coverage(adding selected: Set<String> = []) -> Coverage {
        var count = 0
        var covered = 0.0
        var total = 0.0
        for app in apps {
            let duration = seconds[app.id, default: 0]
            total += duration
            if !app.needsCategory || selected.contains(app.id) {
                count += 1
                covered += duration
            }
        }
        return Coverage(count: count, timeShare: total > 0 ? covered / total : nil)
    }
}

/// Pending changes exist only for the duration of the review. A search never
/// mutates the selection, and bulk actions are limited to the visible candidates.
public struct CategoryChoices: Sendable {
    public enum Scope: String, CaseIterable, Sendable {
        case all, high, review, missing, manual, selected
    }
    private let eligible: Set<String>
    private let automatic: [String: CategorySuggestion]
    public private(set) var manual: [String: CategorySuggestion] = [:]
    public private(set) var selected: Set<String>

    public init(review: CategoryReview, suggestions: [String: CategorySuggestion]) {
        let ids = Set(review.candidates.map(\.id))
        eligible = ids
        automatic = suggestions.filter { ids.contains($0.key) && $0.value.source != .fallback && $0.value.source != .manual }
        selected = Set(automatic.keys)
    }

    public subscript(id: String) -> CategorySuggestion? { manual[id] ?? automatic[id] }
    public var changes: [String: CategorySuggestion] {
        var result = [String: CategorySuggestion]()
        for id in selected { result[id] = self[id] }
        return result
    }

    public mutating func setSelected(_ value: Bool, ids: Set<String>) {
        if value {
            selected.formUnion(ids.filter { self[$0] != nil })
        } else {
            selected.subtract(ids)
        }
    }

    public mutating func assign(_ category: String, ids: Set<String>) {
        guard let choice = CategorySuggestion.manual(category) else { return }
        for id in ids where eligible.contains(id) {
            manual[id] = choice
            selected.insert(id)
        }
    }

    public mutating func restoreAutomatic(_ id: String) {
        manual[id] = nil
        if automatic[id] == nil { selected.remove(id) }
    }

    public func matching(
        _ review: CategoryReview, scope: Scope, query: String, label: (String) -> String = { $0 }
    ) -> [AppInfo] {
        let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        return review.candidates.filter { app in
            guard eligible.contains(app.id) else { return false }
            let suggestion = self[app.id]
            switch scope {
            case .all: break
            case .selected: guard selected.contains(app.id) else { return false }
            case .manual: guard manual[app.id] != nil else { return false }
            case .missing: guard suggestion == nil else { return false }
            case .high:
                guard let suggestion, [.declaration, .spotlight, .catalog].contains(suggestion.source) else { return false }
            case .review:
                guard let suggestion, [.capabilities, .name, .learned].contains(suggestion.source) else { return false }
            }
            guard !terms.isEmpty else { return true }
            let category = suggestion?.category ?? ""
            let text = [app.id, app.name, app.tags, category, label(category)].joined(separator: " ")
            return terms.allSatisfy { text.localizedStandardContains($0) }
        }
    }
}

/// A separate report lens. Each visible interval contributes once. Alternate
/// labels never overwrite the app rule used in the rest of the dashboard.
public struct CategoryBreakdown: Sendable {
    public struct Family: Identifiable, Sendable {
        public let id: String
        public let name: String
        public let members: [String: Double]
        public var seconds: Double { members.values.reduce(0, +) }
    }
    public private(set) var groups = [String: [String: Double]]()
    public private(set) var domains = [String: Double]()
    public private(set) var families = [Family]()
    public private(set) var total = 0.0
    public private(set) var manual = 0.0
    public private(set) var classifiedWeb = 0.0

    public static func group(_ category: String) -> (String, String) {
        let parts = category.components(separatedBy: " / ")
        if parts.count > 1, let root = parts.first, !root.isEmpty, parts.dropFirst().allSatisfy({ !$0.isEmpty }) {
            return (root, parts.dropFirst().joined(separator: " / "))
        }
        switch category {
        case "Development", "Databases", "Infrastructure", "AI": return ("Technology", category)
        case "Music", "Entertainment", "Games", "Video", "Sports": return ("Leisure", category)
        case "Education", "Reference", "News", "Books": return ("Learning", category)
        case "Communication", "Meetings", "Social Networking": return ("Connections", category)
        case "Design", "Photo Video", "Photography", "Graphics Design": return ("Creation", category)
        case "System", "Utilities", "Browsing", "Security": return ("Tools", category)
        case "Business", "Productivity", "Finance": return ("Organization", category)
        default: return (category, category)
        }
    }

    public static func website(_ domain: String, excluding exclusions: String = "") -> String? {
        let key = domain.lowercased()
        guard key.utf8.count <= 253, key.contains("."),
            key.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 46 }),
            !key.split(separator: ".", omittingEmptySubsequences: false).contains(where: { $0.isEmpty }),
            ContextPolicy.host(of: "https://" + key, exclusions: exclusions) == key
        else { return nil }
        var suffix = key[...]
        while suffix.contains(".") {
            switch suffix {
            case "github.com", "gitlab.com", "bitbucket.org", "stackoverflow.com", "developer.apple.com",
                "swift.org", "npmjs.com", "crates.io", "developer.mozilla.org", "docker.com":
                return "Development"
            case "notion.so", "notion.site", "docs.google.com", "calendar.google.com", "trello.com", "linear.app",
                "asana.com", "clickup.com", "office.com", "airtable.com":
                return "Productivity"
            case "mail.google.com", "outlook.live.com", "outlook.office.com", "slack.com", "discord.com",
                "messenger.com", "web.whatsapp.com", "web.telegram.org":
                return "Communication"
            case "meet.google.com", "zoom.us", "teams.microsoft.com": return "Meetings"
            case "figma.com", "canva.com", "dribbble.com", "behance.net": return "Design"
            case "chatgpt.com", "claude.ai", "gemini.google.com", "perplexity.ai": return "AI"
            case "wikipedia.org", "britannica.com": return "Reference"
            case "coursera.org", "udemy.com", "edx.org", "khanacademy.org", "duolingo.com", "alura.com.br":
                return "Education"
            case "music.youtube.com", "spotify.com", "music.apple.com", "soundcloud.com": return "Music"
            case "youtube.com", "youtu.be", "vimeo.com": return "Video"
            case "primevideo.com", "netflix.com", "disneyplus.com", "twitch.tv", "globoplay.globo.com":
                return "Entertainment"
            case "facebook.com", "instagram.com", "linkedin.com", "twitter.com", "x.com", "reddit.com",
                "tiktok.com", "bsky.app", "threads.net":
                return "Social Networking"
            default: break
            }
            suffix = suffix.drop(while: { $0 != "." }).dropFirst()
        }
        return nil
    }

    public init(report: Report, apps: [String: AppInfo], browsers: Set<String> = [], exclusions: String = "") {
        var websiteCache = [String: String]()
        var grouped = [String: [String: Double]]()
        for (id, seconds) in report.apps {
            guard let app = apps[id], let key = CategorySuggestion.family(app) else { continue }
            grouped[key, default: [:]][id] = seconds
        }
        for (key, members) in grouped where members.count >= 2 {
            let names: [String] = members.keys.compactMap { apps[$0]?.name }
            let shortest = names.min { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count < rhs.count }
                return lhs < rhs
            }
            families.append(Family(id: key, name: shortest ?? key, members: members))
        }
        families.sort { lhs, rhs in
            if lhs.seconds == rhs.seconds { return lhs.id < rhs.id }
            return lhs.seconds > rhs.seconds
        }
        for row in report.sessions {
            if Task.isCancelled { return }
            guard let app = apps[row.app], !app.ignored, row.app != Confidential.id else { continue }
            var category = app.category
            if let purpose = row.purpose {
                category = purpose.rawValue
                manual += row.seconds
            } else if browsers.contains(row.app), !row.domain.isEmpty {
                let match: String
                if let cached = websiteCache[row.domain] {
                    match = cached
                } else {
                    match = Self.website(row.domain, excluding: exclusions) ?? ""
                    websiteCache[row.domain] = match
                }
                if !match.isEmpty {
                    category = match
                    classifiedWeb += row.seconds
                    domains[match, default: 0] += row.seconds
                }
            }
            let (parent, child) = Self.group(category)
            groups[parent, default: [:]][child, default: 0] += row.seconds
            total += row.seconds
        }
    }
}
