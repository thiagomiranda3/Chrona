import CoreServices
import Foundation

extension AppInfo {
    public static let uncategorized = "Uncategorized"

    public static func classify(_ id: String, _ name: String, declared: String? = nil) -> String {
        CategorySuggestion.resolve(id, name, declared: declared)?.category ?? uncategorized
    }
}

public struct CategorySuggestion: Sendable, Equatable {
    public enum Source: Sendable { case catalog, declaration, spotlight, name }
    public let category: String
    public let source: Source

    // Resolve exact identifiers before consulting the bundle or the local Spotlight index.
    public static func lookup(_ id: String, _ name: String, url: @autoclosure () -> URL?) -> Self? {
        if let match = known(id) { return match }
        guard let url = url(), url.isFileURL, let bundle = Bundle(url: url),
            bundle.bundleIdentifier?.caseInsensitiveCompare(id) == .orderedSame
        else { return hint(name) }
        let declared = bundle.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String
        return metadata(declared, indexed: indexedCategories(url), name: name)
    }

    static func resolve(_ id: String, _ name: String, declared: String? = nil, indexed: [String] = []) -> Self? {
        known(id) ?? metadata(declared, indexed: indexed, name: name)
    }

    private static func indexedCategories(_ url: URL) -> [String] {
        guard let item = MDItemCreateWithURL(nil, url as CFURL) else { return [] }
        var types = MDItemCopyAttribute(item, kMDItemApplicationCategories) as? [String] ?? []
        if let type = MDItemCopyAttribute(item, "kMDItemAppStoreCategoryType" as CFString) as? String {
            types.append(type)
        }
        return types
    }

    private static func metadata(_ declared: String?, indexed: @autoclosure () -> [String], name: String) -> Self?
    {
        if let category = declared.flatMap(categoryType) {
            return Self(category: category, source: .declaration)
        }
        let matches = Set(indexed().compactMap(categoryType))
        // Conflicting indexed values need a decision, even when the display name looks familiar.
        guard let category = matches.first else { return hint(name) }
        guard matches.count == 1 else { return nil }
        return Self(category: category, source: .spotlight)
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

    private static func hint(_ name: String) -> Self? {
        let category: String
        switch name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "visual studio code", "android studio", "sublime text", "github desktop": category = "Development"
        case "google chrome", "mozilla firefox", "microsoft edge", "brave browser", "tor browser", "web browser":
            category = "Browsing"
        case "microsoft teams", "zoom workplace", "google meet": category = "Meetings"
        case "microsoft outlook", "mozilla thunderbird", "telegram desktop": category = "Communication"
        case "microsoft excel", "microsoft word", "microsoft powerpoint": category = "Productivity"
        case "adobe illustrator", "adobe photoshop", "affinity designer": category = "Design"
        case "vlc media player", "quicktime player": category = "Video"
        default: return nil
        }
        return Self(category: category, source: .name)
    }

    private static func known(_ id: String) -> Self? {
        let key = id.lowercased()
        if let category = catalog[key] { return Self(category: category, source: .catalog) }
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
        ("com.valvesoftware.steam.", "Games"),
    ]

    private static let catalog: [String: String] = {
        let groups: [String: [String]] = [
            "Development": [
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
                "com.tinyspeck.slackmacgap", "com.apple.mail", "com.apple.ichat", "com.apple.mobilesms",
                "com.apple.mobilephone", "com.hnc.discord",
                "com.hnc.discordptb", "com.hnc.discordcanary", "net.whatsapp.whatsapp",
                "net.whatsapp.whatsapp.desktop",
                "org.telegram.desktop", "ru.keepcoder.telegram", "org.whispersystems.signal-desktop",
                "com.microsoft.outlook", "org.mozilla.thunderbird", "com.readdle.smartemail-macos",
                "com.facebook.archon", "com.microsoft.skypeforbusiness", "com.mattermost.desktop",
            ],
            "AI": [
                "com.openai.chat", "com.openai.codex", "com.anthropic.claudefordesktop", "com.ollama.ollama",
                "com.apple.siri.launcher", "com.apple.campo",
                "ai.perplexity.mac", "ai.elementlabs.lmstudio",
            ],
            "Design": [
                "com.figma.desktop", "com.bohemiancoding.sketch3", "com.adobe.photoshop", "com.adobe.illustrator",
                "com.adobe.indesign", "com.adobe.xd", "com.seriflabs.affinitydesigner",
                "com.seriflabs.affinitydesigner2",
                "com.seriflabs.affinityphoto", "com.seriflabs.affinityphoto2", "com.pixelmatorteam.pixelmator.x",
                "org.inkscape.inkscape", "org.blenderfoundation.blender", "org.gimp.gimp", "com.canva.canvaeditor",
            ],
            "Meetings": [
                "us.zoom.xos", "com.microsoft.teams", "com.microsoft.teams2", "com.apple.facetime",
                "com.cisco.webexmeetingsapp", "com.cisco.webex2", "com.skype.skype",
            ],
            "System": [
                "com.apple.finder", "com.apple.systempreferences", "com.apple.activitymonitor",
                "com.apple.appstore", "com.apple.diskutility", "com.apple.console", "com.apple.systemprofiler",
                "com.apple.audio.audiomidisetup", "com.apple.keychainaccess", "com.apple.passwords",
                "com.apple.bluetoothfileexchange", "com.apple.fontbook",
                "com.apple.airport.airportutility", "com.apple.voiceoverutility", "com.apple.printcenter",
                "com.apple.migrateassistant", "com.apple.colorsyncutility", "com.apple.exposelauncher",
                "com.apple.screencontinuity", "com.apple.apps.launcher", "com.apple.backup.launcher",
            ],
            "Infrastructure": [
                "com.docker.docker", "dev.kdrag0n.macos.orbstack", "com.vmware.fusion",
                "com.parallels.desktop.console",
                "org.virtualbox.app.virtualbox", "com.utmapp.utm", "com.apple.screensharing",
                "com.microsoft.rdc.macos",
                "com.tailscale.ipn.macos", "com.wireguard.macos", "com.teamviewer.teamviewer",
                "com.anydesk.anydesk",
                "io.podman_desktop.podman_desktop", "com.apple.remotedesktop",
            ],
            "Databases": [
                "com.tinyapp.tableplus", "org.jkiss.dbeaver.core.product", "com.sequelpro.sequelpro",
                "com.sequel-ace.sequel-ace", "com.postico.postico", "at.eggerapps.postico",
                "at.eggerapps.postico2",
                "com.mongodb.compass", "com.jetbrains.datagrip", "com.redis.redisinsight",
                "org.postgresql.pgadmin4",
            ],
            "Productivity": [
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
                "com.apple.music", "com.apple.garageband10", "com.apple.logic10", "com.spotify.client",
                "org.audacityteam.audacity", "com.ableton.live", "com.apple.voicememos",
            ],
            "Video": [
                "com.apple.quicktimeplayerx", "org.videolan.vlc", "com.colliderli.iina", "com.apple.finalcut",
                "com.apple.imovieapp", "com.blackmagic-design.davinciresolve", "com.obsproject.obs-studio",
                "fr.handbrake.handbrake", "com.adobe.premierepro", "com.adobe.aftereffects",
            ],
            "Photo Video": [
                "com.apple.photos", "com.apple.generativeplaygroundapp", "com.apple.photobooth",
                "com.adobe.lightroomclassiccc7",
            ],
            "Entertainment": ["com.apple.tv", "com.apple.podcasts", "tv.plex.desktop", "com.plexapp.plex"],
            "Games": [
                "com.apple.chess", "com.apple.games", "com.valvesoftware.steam", "com.epicgames.epicgameslauncher",
                "com.roblox.robloxplayer",
            ],
            "Reference": ["com.apple.ibooksx", "com.apple.dictionary", "com.amazon.kindle"],
            "Travel": ["com.apple.maps", "com.apple.findmy"],
            "Finance": ["com.apple.stocks"],
            "Lifestyle": ["com.apple.home"],
            "Weather": ["com.apple.weather"],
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
        apps.filter { $0.category == AppInfo.uncategorized && $0.id != Confidential.id }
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
            if app.category != AppInfo.uncategorized || selected.contains(app.id) {
                count += 1
                covered += duration
            }
        }
        return Coverage(count: count, timeShare: total > 0 ? covered / total : nil)
    }
}
