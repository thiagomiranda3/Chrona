import Foundation

extension PlanImport.Source {
    public var connectionHost: String? {
        switch self {
        case .github: "api.github.com"
        case .gitlab: "gitlab.com"
        case .clickup: "api.clickup.com"
        case .linear, .linearProjects: "api.linear.app"
        case .asana: "app.asana.com"
        case .notion: "api.notion.com"
        case .projects, .todoist: "api.todoist.com"
        case .tasks, .jira: nil
        }
    }
}

/// Direct, short-lived requests for planner integrations. Redirects are rejected.
public enum PlanConnection {
    public enum Issue: Error { case invalid, denied, limited, unavailable, response }

    private final class DirectOnly: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    static func request(_ source: PlanImport.Source, token: String, database: String, cursor: String?) throws
        -> URLRequest
    {
        guard source.supportsPublicIssues || (!token.isEmpty && !token.hasPrefix("github_pat_") && !token.hasPrefix("ghp_")),
            (source == .clickup) == token.hasPrefix("pk_"), source.isLinear == token.hasPrefix("lin_api_"),
            token.utf8.count <= 4096,
            token.utf8.allSatisfy({ (33...126).contains($0) }),
            (cursor?.utf8.count ?? 0) <= 2048
        else { throw Issue.invalid }
        guard let host = source.connectionHost else { throw Issue.invalid }
        var request: URLRequest
        switch source {
        case .clickup:
            guard token.count > 3, (1...40).contains(database.utf8.count),
                database.utf8.allSatisfy({ (48...57).contains($0) }),
                let page = Int(cursor ?? "0"), (0...4).contains(page)
            else { throw Issue.invalid }
            var components = URLComponents()
            components.scheme = "https"
            components.host = host
            components.path = "/api/v2/list/\(database)/task"
            components.queryItems = [
                URLQueryItem(name: "page", value: String(page)), URLQueryItem(name: "archived", value: "false"),
                URLQueryItem(name: "include_closed", value: "false"),
                URLQueryItem(name: "subtasks", value: "false"),
                URLQueryItem(name: "order_by", value: "id"),
            ]
            guard let url = components.url else { throw Issue.invalid }
            request = URLRequest(url: url)
        case .linear, .linearProjects:
            guard token.count > 8, database.isEmpty, let url = URL(string: "https://\(host)/graphql") else {
                throw Issue.invalid
            }
            let issues = """
                query ChronaAssigned($after: String) {
                  viewer {
                    assignedIssues(first: 50, after: $after, includeArchived: false,
                      filter: {state: {type: {nin: ["completed", "canceled"]}}}) {
                      nodes { id identifier title dueDate project { name } state { type } }
                      pageInfo { hasNextPage endCursor }
                    }
                  }
                }
                """
            let projects = """
                query ChronaProjects($after: String) {
                  projects(first: 50, after: $after, includeArchived: false,
                    filter: {status: {type: {nin: ["completed", "canceled"]}}}) {
                    nodes { id name status { type } }
                    pageInfo { hasNextPage endCursor }
                  }
                }
                """
            request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let variables = cursor.map { ["after": $0] } ?? [:]
            request.httpBody = try JSONSerialization.data(
                withJSONObject: [
                    "query": source.importsProjects ? projects : issues, "variables": variables,
                ] as [String: Any])
        case .gitlab:
            guard token.isEmpty, let project = Int64(database), project > 0, String(project) == database,
                let page = Int(cursor ?? "1"), (1...10).contains(page)
            else { throw Issue.invalid }
            var components = URLComponents()
            components.scheme = "https"
            components.host = host
            components.path = "/api/v4/projects/\(project)/issues"
            components.queryItems = [
                URLQueryItem(name: "state", value: "opened"), URLQueryItem(name: "scope", value: "all"),
                URLQueryItem(name: "issue_type", value: "issue"), URLQueryItem(name: "confidential", value: "false"),
                URLQueryItem(name: "per_page", value: "50"), URLQueryItem(name: "page", value: String(page)),
            ]
            guard let url = components.url else { throw Issue.invalid }
            request = URLRequest(url: url)
            request.setValue("Chrona-macOS", forHTTPHeaderField: "User-Agent")
        case .github:
            let path = database.split(separator: "/", omittingEmptySubsequences: false)
            let allowed = CharacterSet(
                charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.")
            guard path.count == 2, path[0].count <= 39, path[1].count <= 100,
                path.allSatisfy({
                    !$0.isEmpty && $0 != "." && $0 != ".." && $0.unicodeScalars.allSatisfy(allowed.contains)
                }),
                token.isEmpty || token.hasPrefix("github_pat_"),
                let page = Int(cursor ?? "1"), (1...10).contains(page)
            else { throw Issue.invalid }
            var components = URLComponents()
            components.scheme = "https"
            components.host = host
            components.path = "/repos/\(database)/issues"
            components.queryItems = [
                URLQueryItem(name: "state", value: "open"), URLQueryItem(name: "per_page", value: "50"),
                URLQueryItem(name: "page", value: String(page)),
            ]
            guard let url = components.url else { throw Issue.invalid }
            request = URLRequest(url: url)
            request.setValue("2026-03-10", forHTTPHeaderField: "X-GitHub-Api-Version")
            request.setValue("Chrona-macOS", forHTTPHeaderField: "User-Agent")
        case .notion:
            let raw = database.replacingOccurrences(of: "-", with: "")
            guard raw.utf8.count == 32, raw.allSatisfy(\.isHexDigit),
                database == raw || UUID(uuidString: database) != nil,
                let url = URL(string: "https://\(host)/v1/data_sources/\(raw)/query")
            else { throw Issue.invalid }
            request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("2026-12-01", forHTTPHeaderField: "Notion-Version")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            var body: [String: Any] = ["page_size": 50, "result_type": "page"]
            if let cursor { body["start_cursor"] = cursor }
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        case .asana:
            guard !token.hasPrefix("ntn_"), !token.hasPrefix("secret_"),
                (1...40).contains(database.utf8.count), database.utf8.allSatisfy({ (48...57).contains($0) })
            else { throw Issue.invalid }
            var components = URLComponents()
            components.scheme = "https"
            components.host = host
            components.path = "/api/1.0/projects/\(database)/tasks"
            components.queryItems = [
                URLQueryItem(name: "limit", value: "50"), URLQueryItem(name: "completed_since", value: "now"),
                URLQueryItem(name: "opt_fields", value: "gid,resource_type,name,completed,due_on,due_at"),
            ]
            if let cursor { components.queryItems?.append(URLQueryItem(name: "offset", value: cursor)) }
            guard let url = components.url else { throw Issue.invalid }
            request = URLRequest(url: url)
        case .projects, .todoist:
            guard !token.hasPrefix("ntn_"), !token.hasPrefix("secret_") else { throw Issue.invalid }
            var components = URLComponents()
            components.scheme = "https"
            components.host = host
            components.path = source == .projects ? "/api/v1/projects" : "/api/v1/tasks"
            components.queryItems = [URLQueryItem(name: "limit", value: "50")]
            if let cursor { components.queryItems?.append(URLQueryItem(name: "cursor", value: cursor)) }
            guard let url = components.url else { throw Issue.invalid }
            request = URLRequest(url: url)
        case .tasks, .jira: throw Issue.invalid
        }
        if !token.isEmpty {
            request.setValue(
                (source.isLinear || source == .clickup) ? token : "Bearer " + token,
                forHTTPHeaderField: "Authorization")
        }
        request.setValue(
            source == .github ? "application/vnd.github+json" : "application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 20
        return request
    }

    public static func read(_ source: PlanImport.Source, token: String, database: String, extended: Bool = false)
        async throws
        -> PlanImport
    {
        let session = ephemeralSession()
        defer { session.invalidateAndCancel() }
        return try await fetch(source, token: token, database: database, extended: extended) { request in
            try await readOnce(request, session: session)
        }
    }

    private static func ephemeralSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCredentialStorage = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.timeoutIntervalForResource = 30
        return URLSession(configuration: configuration, delegate: DirectOnly(), delegateQueue: nil)
    }

    static func readOnce(_ request: URLRequest) async throws -> Data {
        let session = ephemeralSession()
        defer { session.invalidateAndCancel() }
        return try await readOnce(request, session: session)
    }

    static func createTask(_ request: URLRequest, source: PlanImport.Source) async throws -> Data {
        guard request.httpMethod == "POST", let url = request.url, url.scheme == "https",
            url.host == source.connectionHost, url.port == nil, url.user == nil, url.password == nil,
            (source == .asana && url.path == "/api/1.0/tasks")
                || (source == .notion && url.path == "/v1/pages" && url.query == nil)
                || (source == .todoist && url.path == "/api/v1/tasks" && url.query == nil)
                || (source == .clickup && url.path.wholeMatch(of: /\/api\/v2\/list\/[0-9]+\/task/) != nil)
        else { throw Issue.invalid }
        let session = ephemeralSession()
        defer { session.invalidateAndCancel() }
        return try await readOnce(request, session: session, expected: source == .asana ? 201 : 200)
    }

    static func createIssue(_ request: URLRequest, source: PlanImport.Source) async throws -> Data {
        guard source == .github || source == .gitlab, request.httpMethod == "POST",
            let url = request.url, url.host == source.connectionHost, url.scheme == "https",
            url.user == nil, url.password == nil, url.port == nil, url.query == nil, url.fragment == nil,
            url.path.hasSuffix("/issues")
        else { throw Issue.invalid }
        let session = ephemeralSession()
        defer { session.invalidateAndCancel() }
        return try await readOnce(request, session: session, expected: 201)
    }

    private static func readOnce(_ request: URLRequest, session: URLSession, expected: Int = 200) async throws
        -> Data
    {
        try Task.checkCancellation()
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, response.url == request.url else {
            throw Issue.response
        }
        try check(status: http.statusCode, expected: expected)
        guard response.expectedContentLength <= PlanImport.limit else { throw PlanImport.Issue.large }
        var data = Data()
        for try await byte in bytes {
            guard data.count < PlanImport.limit else { throw PlanImport.Issue.large }
            data.append(byte)
        }
        return data
    }

    static func check(status: Int, expected: Int = 200) throws {
        guard status != expected else { return }
        switch status {
        case 401, 403, 404: throw Issue.denied
        case 429: throw Issue.limited
        default: throw Issue.unavailable
        }
    }

    static func fetch(
        _ source: PlanImport.Source, token: String, database: String, extended: Bool = false,
        page: (URLRequest) async throws -> Data
    ) async throws -> PlanImport {
        struct Continuation: Decodable {
            let next_page: PlanImport.AsanaCursor?
            let next_cursor: String?
            let has_more: Bool?
        }
        if source == .jira {
            guard token.isEmpty, !extended else { throw Issue.invalid }
            return try await JiraIssues.read(database, page: page)
        }
        // ClickUp pages contain up to 100 records. All reviews are bounded to 500 records.
        let maximum = extended && source != .clickup ? 10 : 5
        if source == .gitlab {
            var issues = [PlanImport.GitLabIssue]()
            for index in 1...maximum {
                try Task.checkCancellation()
                let query = try request(source, token: token, database: database, cursor: String(index))
                let data = try await page(query)
                try Task.checkCancellation()
                guard data.count <= PlanImport.limit else { throw PlanImport.Issue.large }
                let batch = try JSONDecoder().decode([PlanImport.GitLabIssue].self, from: data)
                guard batch.count <= 50, batch.allSatisfy({ String($0.project_id) == database }) else {
                    throw Issue.response
                }
                issues += batch
                if batch.count < 50 { return try PlanImport(gitLab: issues, more: false) }
            }
            return try PlanImport(gitLab: issues, more: true)
        }
        if source == .github {
            var issues = [PlanImport.GitHubIssue]()
            for index in 1...maximum {
                try Task.checkCancellation()
                let query = try request(source, token: token, database: database, cursor: String(index))
                let data = try await page(query)
                try Task.checkCancellation()
                guard data.count <= PlanImport.limit else { throw PlanImport.Issue.large }
                let batch = try JSONDecoder().decode([PlanImport.GitHubIssue].self, from: data)
                guard batch.count <= 50 else { throw Issue.response }
                issues += batch
                if batch.count < 50 { return try PlanImport(issues: issues, more: false) }
            }
            return try PlanImport(issues: issues, more: true)
        }
        var pages = [Data]()
        var cursor: String?
        var seen = Set<String>()
        for _ in 0..<maximum {
            try Task.checkCancellation()
            let data = try await page(request(source, token: token, database: database, cursor: cursor))
            try Task.checkCancellation()
            guard data.count <= PlanImport.limit else { throw PlanImport.Issue.large }
            pages.append(data)
            if source == .clickup {
                let result = try JSONDecoder().decode(PlanImport.ClickUpPage.self, from: data)
                guard result.tasks.count <= 100 else { throw Issue.response }
                guard result.more else { break }
                cursor = String(pages.count)
                continue
            }
            if source.isLinear {
                let result = try JSONDecoder().decode(PlanImport.LinearPage.self, from: data).connection(source)
                guard result.nodes.count <= 50 else { throw Issue.response }
                guard let next = result.next else { break }
                guard seen.insert(next).inserted else { throw Issue.response }
                cursor = next
                continue
            }
            let result = try JSONDecoder().decode(Continuation.self, from: data)
            let offset = source == .asana ? result.next_page?.offset : result.next_cursor
            guard result.has_more != false, let next = offset, !next.isEmpty else { break }
            guard seen.insert(next).inserted else { throw Issue.response }
            cursor = next
        }
        return try PlanImport(pages: pages, source: source)
    }
}

extension Store {
    public func auditPlanRead(_ source: PlanImport.Source, at now: Date = .now) throws {
        guard mode == .professional, source != .tasks else { throw HistoryError.disabled }
        let (client, permission) = try source.readScope()
        try db.write { db in
            try Self.recordAccess(
                db, client: client, operation: "planning.request", permissions: [permission], now: now)
        }
    }
}

extension PlanImport.Source {
    func readScope() throws -> (String, String) {
        let client: String
        let permission: String
        switch self {
        case .notion: (client, permission) = ("Notion", "pages.read")
        case .asana: (client, permission) = ("Asana", "tasks.read")
        case .todoist: (client, permission) = ("Todoist", "tasks.read")
        case .projects: (client, permission) = ("Todoist", "projects.read")
        case .clickup: (client, permission) = ("ClickUp", "tasks.read")
        case .linear: (client, permission) = ("Linear", "issues.read")
        case .linearProjects: (client, permission) = ("Linear", "projects.read")
        case .jira: (client, permission) = ("Jira Cloud", "issues.read")
        case .gitlab: (client, permission) = ("GitLab", "issues.read")
        case .github: (client, permission) = ("GitHub", "issues.read")
        case .tasks: throw HistoryError.disabled
        }
        return (client, permission)
    }
}
