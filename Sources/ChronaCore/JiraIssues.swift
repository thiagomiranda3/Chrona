import Foundation

/// A one-time list of public issue keys at a single Jira Cloud site.
public struct JiraIssues: Sendable {
    public let host: String
    public let keys: [String]
    public var destination: String { host + "/" + keys.joined(separator: ",") }

    public init(site: String, issues: String) throws {
        guard site.utf8.count <= 90, issues.utf8.count <= 512, site.utf8.allSatisfy({ $0 < 128 }),
            issues.utf8.allSatisfy({ $0 < 128 })
        else { throw PlanConnection.Issue.invalid }
        let name = site.trimmingCharacters(in: .whitespaces).lowercased()
        let host = name.contains(".") ? name : name + ".atlassian.net"
        let keys = issues.split(separator: ",", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespaces).uppercased()
        }
        guard Self.site(host), (1...10).contains(keys.count), Set(keys).count == keys.count,
            keys.allSatisfy(Self.validKey)
        else { throw PlanConnection.Issue.invalid }
        self.host = host
        self.keys = keys
    }

    private static func site(_ host: String) -> Bool {
        host.wholeMatch(of: /[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.atlassian\.net/) != nil
    }

    private static func validKey(_ key: String) -> Bool {
        key.wholeMatch(of: /[A-Z][A-Z0-9_]{0,29}-[1-9][0-9]{0,15}/) != nil
    }

    struct Issue: Decodable {
        struct Fields: Decodable {
            struct Status: Decodable {
                struct Category: Decodable { let key: String }
                let statusCategory: Category
            }
            struct Project: Decodable { let key: String }
            struct Resolution: Decodable {}
            struct Timing: Decodable { let originalEstimateSeconds: Int? }
            let summary: String
            let status: Status
            let project: Project
            let resolution: Resolution?
            let duedate: String?
            let timetracking: Timing?
            let timeoriginalestimate: Int?
        }
        let id: String
        let key: String
        let address: String
        let fields: Fields
        enum CodingKeys: String, CodingKey {
            case id, key
            case address = "self"
            case fields
        }

        var site: String? {
            guard let number = Int64(id), number > 0, String(number) == id, JiraIssues.validKey(key),
                String(key.prefix(while: { $0 != "-" })) == fields.project.key,
                let host = URL(string: address)?.host, JiraIssues.site(host),
                address == "https://\(host)/rest/api/3/issue/\(id)"
            else { return nil }
            return host
        }
    }

    struct Page: Decodable {
        let issues: [Issue]
        let nextPageToken: String?
        let isLast: Bool?
    }

    static func read(_ destination: String, page: (URLRequest) async throws -> Data) async throws -> PlanImport {
        let parts = destination.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2 else { throw PlanConnection.Issue.invalid }
        let input = try Self(site: String(parts[0]), issues: String(parts[1]))
        var results = [Issue]()
        var bytes = 0
        for key in input.keys {
            try Task.checkCancellation()
            var components = URLComponents()
            components.scheme = "https"
            components.host = input.host
            components.path = "/rest/api/3/issue/" + key
            let fields = "summary,status,project,resolution,duedate,timetracking"
            components.queryItems = [URLQueryItem(name: "fields", value: fields)]
            guard let url = components.url else { throw PlanConnection.Issue.invalid }
            var request = URLRequest(url: url, timeoutInterval: 20)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.setValue("Chrona-macOS", forHTTPHeaderField: "User-Agent")
            let data = try await page(request)
            try Task.checkCancellation()
            guard data.count <= PlanImport.limit - bytes else { throw PlanImport.Issue.large }
            bytes += data.count
            let issue = try JSONDecoder().decode(Issue.self, from: data)
            guard issue.key == key, issue.site == input.host else { throw PlanConnection.Issue.response }
            results.append(issue)
        }
        return try PlanImport(jira: results, more: false)
    }
}

extension PlanImport {
    init(jira issues: [JiraIssues.Issue], more: Bool, calendar: Calendar = .current) throws {
        guard issues.count <= 500 else { throw Issue.large }
        var rows = [Item]()
        var seen = Set<String>()
        var keys = Set<String>()
        for issue in issues {
            guard let site = issue.site else { throw Issue.malformed }
            let id = Self.key(.jira, site + "/" + issue.id)
            guard seen.insert(id).inserted, keys.insert(site + "/" + issue.key).inserted else {
                throw Issue.duplicate
            }
            let fields = issue.fields
            let summary = fields.summary.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = issue.key + " " + summary
            guard fields.resolution == nil, ["new", "indeterminate"].contains(fields.status.statusCategory.key),
                !summary.isEmpty, title.isWorkLabel, title.rangeOfCharacter(from: .controlCharacters) == nil
            else { continue }
            let due = try fields.duedate.map { day -> Date in
                guard day.utf8.count == 10 else { throw Issue.malformed }
                return try Self.localDate(day, calendar: calendar)
            }
            let seconds = fields.timetracking?.originalEstimateSeconds ?? fields.timeoriginalestimate ?? 0
            let minutes = (1...36_000_000).contains(seconds) ? (seconds + 59) / 60 : nil
            rows.append(Item(id: id, title: title, due: due, minutes: minutes, sourceProject: fields.project.key))
        }
        source = .jira
        items = rows
        skipped = issues.count - rows.count
        self.more = more
    }
}
