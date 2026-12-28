import Foundation

/// Direct task creation requires a fresh project or list review. No queue, retries or stored credentials.
public struct TaskDestination: Sendable, Equatable {
    public typealias Failure = IssueCreationFailure
    public let source: PlanImport.Source
    public let id: String
    public let name: String
    public let parent: String
    public let parentID: String
    public let shared: Bool?
    public let titleColumn: String?
    private let creator: String?

    private struct TodoistProject: Decodable {
        let id, name: String
        let is_archived, is_deleted, is_frozen, is_shared: Bool
        let creator_uid: String?
        let workspace_id: String?
    }

    private struct Space: Decodable {
        let name: String
        let id: String?
        let gid: String?
    }
    private struct ListInfo: Decodable {
        let id: String
        let name: String
        let archived: Bool
        let space: Space
    }
    private struct ProjectInfo: Decodable {
        struct Project: Decodable {
            let gid: String
            let name: String
            let archived: Bool
            let workspace: Space
        }
        let data: Project
    }

    public init(_ source: PlanImport.Source, id: String, response: Data) throws {
        guard response.count <= PlanImport.limit, Self.validID(id, source: source) else { throw Failure.invalid }
        let decoder = JSONDecoder()
        var sharing: Bool?
        var author: String?
        var column: String?
        switch source {
        case .notion:
            let table = try decoder.decode(NotionTable.self, from: response)
            let columns = table.properties.filter { $0.value.type == "title" }
            guard table.object == "data_source", !table.in_trash, table.database_type == nil,
                table.parent.type == "database_id", let database = table.parent.database_id,
                UUID(uuidString: database) != nil, Self.sameTable(table.id, id),
                columns.count == 1, let key = columns.first?.key, Self.label(key),
                columns.first?.value.id == "title"
            else { throw Failure.changed }
            parentID = database
            parent = "Notion"
            name = table.title.map(\.plain_text).joined()
            column = key
        case .todoist:
            let project = try decoder.decode(TodoistProject.self, from: response)
            guard !project.is_archived, !project.is_deleted, !project.is_frozen, project.id == id else {
                throw Failure.changed
            }
            parent = "Todoist"
            parentID = project.workspace_id ?? ""
            guard parentID.isEmpty || Self.validID(parentID, source: .todoist) else { throw Failure.changed }
            name = project.name
            sharing = project.is_shared
            author = project.creator_uid
        case .asana:
            let project = try decoder.decode(ProjectInfo.self, from: response).data
            guard !project.archived, project.gid == id, let gid = project.workspace.gid else {
                throw Failure.changed
            }
            parentID = gid
            parent = project.workspace.name
            name = project.name
        case .clickup:
            let list = try decoder.decode(ListInfo.self, from: response)
            guard !list.archived, list.id == id, let space = list.space.id else { throw Failure.changed }
            parentID = space
            parent = list.space.name
            name = list.name
        default: throw Failure.invalid
        }
        self.id = id
        self.source = source
        titleColumn = column
        shared = sharing
        creator = author
        guard source == .notion || source == .todoist || Self.numeric(parentID), Self.label(name),
            Self.label(parent)
        else {
            throw Failure.changed
        }
    }

    private struct NotionSpan: Decodable { let plain_text: String }
    private struct NotionParent: Decodable {
        let type: String
        let database_id, data_source_id: String?
    }
    private struct NotionColumn: Decodable {
        let id, type: String
        let title: [NotionSpan]?
        enum CodingKeys: String, CodingKey { case id, type, title }
        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            id = try values.decode(String.self, forKey: .id)
            type = try values.decode(String.self, forKey: .type)
            // The schema uses an object here. A page carries an array of text fragments.
            title = try? values.decode([NotionSpan].self, forKey: .title)
        }
    }
    private struct NotionTable: Decodable {
        let object, id: String
        let in_trash: Bool
        let database_type: String?
        let title: [NotionSpan]
        let properties: [String: NotionColumn]
        let parent: NotionParent
    }
    private static func sameTable(_ reference: String, _ requested: String) -> Bool {
        UUID(uuidString: reference) != nil
            && reference.replacingOccurrences(of: "-", with: "").lowercased()
                == requested.replacingOccurrences(of: "-", with: "").lowercased()
    }

    private static func validID(_ value: String, source: PlanImport.Source) -> Bool {
        if source == .notion {
            return UUID(uuidString: value) != nil
                || (value.utf8.count == 32
                    && value.utf8.allSatisfy {
                        (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
                    })
        }
        if source == .todoist {
            return (1...64).contains(value.utf8.count)
                && value.utf8.allSatisfy {
                    (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
                }
        }
        return numeric(value)
    }

    private static func numeric(_ value: String) -> Bool {
        (1...40).contains(value.utf8.count) && value.utf8.allSatisfy { (48...57).contains($0) }
    }

    private static func label(_ value: String) -> Bool {
        value.isWorkLabel && value.rangeOfCharacter(from: .controlCharacters) == nil
            && value.unicodeScalars.allSatisfy { !$0.properties.isBidiControl }
    }

    private static func request(
        _ source: PlanImport.Source, id: String, token: String, title: String? = nil, column: String? = nil
    )
        throws -> URLRequest
    {
        guard [.clickup, .asana, .todoist, .notion].contains(source), validID(id, source: source) else {
            throw Failure.invalid
        }
        if source == .notion && !(token.hasPrefix("ntn_") || token.hasPrefix("secret_")) { throw Failure.invalid }
        var request = try PlanConnection.request(source, token: token, database: id, cursor: nil)
        guard let url = request.url, var path = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw Failure.invalid
        }
        path.queryItems = nil
        if let title {
            guard Self.label(title), title.count <= 175 else { throw Failure.invalid }
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if source == .notion {
                guard let column, Self.label(column) else { throw Failure.invalid }
                path.path = "/v1/pages"
                let parent = ["type": "data_source_id", "data_source_id": id]
                let text: [String: Any] = ["type": "text", "text": ["content": title]]
                let object: [String: Any] = ["parent": parent, "properties": [column: ["title": [text]]]]
                request.httpBody = try JSONSerialization.data(withJSONObject: object)
            } else if source == .todoist {
                // Todoist turns @name into a label and removes it from the title.
                guard !title.contains("@") else { throw Failure.invalid }
                request.httpBody = try JSONSerialization.data(withJSONObject: ["project_id": id, "content": title])
            } else if source == .asana {
                path.path = "/api/1.0/tasks"
                path.queryItems = [URLQueryItem(name: "opt_fields", value: "gid,name,completed,projects.gid")]
                request.httpBody = try JSONSerialization.data(withJSONObject: [
                    "data": ["projects": [id], "name": title]
                ])
            } else {
                request.httpBody = try JSONSerialization.data(withJSONObject: [
                    "name": title, "check_required_custom_fields": true,
                ])
            }
        } else if source == .notion {
            request.httpBody = nil
            request.httpMethod = "GET"
            path.path = "/v1/data_sources/" + id
        } else if source == .todoist {
            path.path = "/api/v1/projects/" + id
        } else if source == .asana {
            path.path = "/api/1.0/projects/" + id
            path.queryItems = [
                URLQueryItem(name: "opt_fields", value: "gid,name,archived,workspace.gid,workspace.name")
            ]
        } else {
            path.path = "/api/v2/list/" + id
        }
        guard let url = path.url else { throw Failure.invalid }
        request.url = url
        return request
    }

    public static func check(_ source: PlanImport.Source, id: String, plan: WorkPlan, store: Store, token: String)
        async throws -> Self
    {
        try await check(source, id: id, plan: plan, store: store, token: token) {
            try await PlanConnection.readOnce($0)
        }
    }

    static func check(
        _ source: PlanImport.Source, id: String, plan: WorkPlan, store: Store, token: String,
        send: (URLRequest) async throws -> Data
    ) async throws -> Self {
        let read = try request(source, id: id, token: token)
        try Task.checkCancellation()
        try store.validateIssue(plan, source: source, writing: false)
        try Task.checkCancellation()
        let response = try await send(read)
        try Task.checkCancellation()
        return try Self(source, id: id, response: response)
    }

    public struct Receipt: Sendable {
        public let id: String
        public let linked: Bool
    }

    public func create(_ plan: WorkPlan, title: String, store: Store, token: String) async throws -> Receipt {
        try await create(plan, title: title, store: store, token: token) { request in
            if request.httpMethod == "POST" { return try await PlanConnection.createTask(request, source: source) }
            return try await PlanConnection.readOnce(request)
        }
    }

    func create(
        _ plan: WorkPlan, title: String, store: Store, token: String,
        send: (URLRequest) async throws -> Data
    ) async throws -> Receipt {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let post = try Self.request(source, id: id, token: token, title: clean, column: titleColumn)
        try await IssueCreation.pending.reserve(plan.id)
        do {
            let current = try await Self.check(source, id: id, plan: plan, store: store, token: token, send: send)
            guard current == self else { throw Failure.changed }
            try Task.checkCancellation()
            try store.validateIssue(plan, source: source, writing: true)
            try Task.checkCancellation()
            let taskID: String
            do {
                taskID = try confirm(await send(post), title: clean)
            } catch { throw Failure.uncertain }
            let digest = PlanImport.key(source, taskID)
            let linked = !Task.isCancelled && (try? store.linkIssue(plan, digest: digest)) == true
            await IssueCreation.pending.release(plan.id)
            return Receipt(id: taskID, linked: linked)
        } catch {
            await IssueCreation.pending.release(plan.id)
            throw error
        }
    }

    private func confirm(_ data: Data, title: String) throws -> String {
        struct Ref: Decodable { let gid: String }
        struct TaskInfo: Decodable {
            let gid: String
            let name: String
            let completed: Bool
            let projects: [Ref]
        }
        struct Asana: Decodable { let data: TaskInfo }
        struct ListID: Decodable { let id: String }
        struct ClickUp: Decodable {
            let id: String
            let name: String
            let list: ListID
        }
        let decoder = JSONDecoder()
        guard data.count <= PlanImport.limit else { throw Failure.uncertain }
        if source == .asana {
            let task = try decoder.decode(Asana.self, from: data).data
            guard Self.numeric(task.gid), !task.completed, task.name == title, task.projects.map(\.gid) == [id]
            else {
                throw Failure.uncertain
            }
            return task.gid
        }
        if source == .notion {
            struct Page: Decodable {
                let object, id: String
                let in_trash: Bool
                let parent: NotionParent
                let properties: [String: NotionColumn]
            }
            let page = try decoder.decode(Page.self, from: data)
            guard page.object == "page", !page.in_trash, UUID(uuidString: page.id) != nil,
                page.parent.type == "data_source_id", let reference = page.parent.data_source_id,
                Self.sameTable(reference, id), page.parent.database_id.map({ $0 == parentID }) ?? true,
                let key = titleColumn, let column = page.properties[key], column.type == "title",
                column.id == "title", column.title?.map(\.plain_text).joined() == title
            else { throw Failure.uncertain }
            return page.id
        }
        if source == .todoist {
            struct Todoist: Decodable {
                let id, project_id, content: String
                let checked, is_deleted: Bool
            }
            let task = try decoder.decode(Todoist.self, from: data)
            guard Self.validID(task.id, source: .todoist), task.project_id == id, !task.checked,
                !task.is_deleted, task.content == title
            else { throw Failure.uncertain }
            return task.id
        }
        let task = try decoder.decode(ClickUp.self, from: data)
        guard task.list.id == id, task.name == title, Self.label(task.id),
            task.id.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) }
            )
        else { throw Failure.uncertain }
        return task.id
    }
}
