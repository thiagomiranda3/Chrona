import ChronaCore
import Foundation

typealias Object = [String: Any]
let versions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
let descriptions = [
    "usage_summary": "Active seconds grouped by app, category and local date.",
    "application_journey": "First and last use, active days, return dates and gaps by bundle identifier.",
    "weekend_analysis": "Workdays versus days off, totals, per-active-day averages and app mix.",
    "focus_summary": "Focus seconds, longest block, switches, context changes and returns under ten seconds.",
]

func respond(_ id: Any, result: Object? = nil, error: Int = -32600, message: String = "Invalid request") {
    var response: Object = ["jsonrpc": "2.0", "id": id]
    if let result { response["result"] = result } else { response["error"] = ["code": error, "message": message] }
    if var data = try? JSONSerialization.data(withJSONObject: response) {
        data.append(10)
        FileHandle.standardOutput.write(data)
    }
}

func object<T: Encodable>(_ value: T) throws -> Any {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    return try JSONSerialization.jsonObject(with: encoder.encode(value))
}

func group(_ data: DayGroup) throws -> Object {
    var out = try object(data) as! Object
    out["average"] = data.average
    return out
}

func call(_ name: String, _ args: Object) throws -> Object {
    let flags = Array(CommandLine.arguments.dropFirst())
    guard flags.isEmpty || flags == ["--professional"] else { throw HistoryError.disabled }
    let mode: TrackingMode = flags.isEmpty ? .personal : .professional
    #if DEBUG
        let file =
            ProcessInfo.processInfo.environment["CHRONA_TEST_DATABASE"].map { URL(fileURLWithPath: $0) }
            ?? Store.location
    #else
        let file = Store.location
    #endif
    let store = try Store.forClient(url: StorageRoute(mode: mode, root: file).active(), mode: mode)
    let cal = Calendar.current
    let now = Date()
    let days = args["days"] as? Int ?? 30
    let start = cal.date(byAdding: .day, value: 1 - days, to: cal.startOfDay(for: now))!
    let range = DateInterval(start: start, end: now)
    var data = try store.history(range, mcp: true)
    if let app = args["bundleID"] as? String {
        data = Archive(apps: data.apps, sessions: data.sessions.filter { $0.app == app })
    }
    let report = Report(
        data, in: range, workdays: try store.get("workdays", Set([2, 3, 4, 5, 6])),
        focusMinutes: try store.get("focus", 25))
    try store.auditMCP(name)
    switch name {
    case "application_journey": return ["journeys": try object(report.journeys)]
    case "weekend_analysis":
        return ["workdays": try group(report.weekdays), "daysOff": try group(report.weekends)]
    case "focus_summary":
        return [
            "focusSeconds": report.focusSeconds, "longestBlock": report.focus.map(\.duration).max() ?? 0,
            "switches": report.switches, "returns": report.returns,
            "contextChanges": report.interruptions, "quickReturns": report.quickReturns,
            "quickReturnSeconds": report.quickReturnSeconds, "shortSessions": report.histogram[0],
        ]
    default:
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return [
            "seconds": report.total, "apps": report.apps, "categories": report.categories,
            "daily": Dictionary(
                uniqueKeysWithValues: report.daily.map { (formatter.string(from: $0.key), $0.value) }),
        ]
    }
}

func runCLI(_ arguments: [String]) throws {
    if arguments.isEmpty || arguments == ["--help"] {
        print(
            """
            Chrona local API v1
            chrona-mcp --cli total|day|week|hour|weekday|app|category [options]
            --days N  --offset N  --app ID  --category NAME  --weekday 1...7
            --minimum SECONDS  --format json|csv|text  --professional
            Pipe the grant key from your credential manager on standard input.
            """)
        return
    }
    guard let group = LocalQuery.Group(rawValue: arguments[0]) else { throw HistoryError.invalid }
    var args = arguments.dropFirst()
    var mode: TrackingMode = .personal
    var options = [String: String]()
    while let flag = args.popFirst() {
        if flag == "--professional", mode == .personal {
            mode = .professional
            continue
        }
        guard ["--days", "--offset", "--app", "--category", "--weekday", "--minimum", "--format"].contains(flag),
            options[flag] == nil, let value = args.popFirst(), !value.hasPrefix("--")
        else { throw HistoryError.invalid }
        options[flag] = value
    }
    func number(_ flag: String, _ fallback: Int) throws -> Int {
        guard let raw = options[flag] else { return fallback }
        guard let value = Int(raw) else { throw HistoryError.invalid }
        return value
    }
    let query = try LocalQuery(
        group, days: number("--days", 1), offset: number("--offset", 0),
        app: options["--app"], category: options["--category"],
        weekday: options["--weekday"] == nil ? nil : number("--weekday", 0), minimum: number("--minimum", 0))
    let format = options["--format"] ?? "json"
    guard ["json", "csv", "text"].contains(format) else { throw HistoryError.invalid }
    guard isatty(STDIN_FILENO) == 0, let key = readLine(), key.utf8.count == 72 else {
        throw HistoryError.disabled
    }
    #if DEBUG
        let base =
            ProcessInfo.processInfo.environment["CHRONA_TEST_DATABASE"].map { URL(fileURLWithPath: $0) }
            ?? Store.location
    #else
        let base = Store.location
    #endif
    let store = try Store.forClient(url: StorageRoute(mode: mode, root: base).active(), mode: mode)
    let dataset = try store.dataset(query, key: key)
    switch format {
    case "csv": print(dataset.csv, terminator: "")
    case "text":
        for row in dataset.rows {
            let label = row.label.components(separatedBy: .controlCharacters).joined(separator: " ")
            print(label + " · " + row.seconds.elapsed)
        }
    default:
        FileHandle.standardOutput.write(try dataset.json() + Data([10]))
    }
}

if CommandLine.arguments.dropFirst().first == "--cli" {
    do {
        try runCLI(Array(CommandLine.arguments.dropFirst(2)))
        exit(0)
    } catch {
        let message: String
        if case HistoryError.invalid = error {
            message = "Invalid options. See --cli --help."
        } else {
            message = "Access denied or data unavailable."
        }
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(1)
    }
}

// Firefox launches a native host with its manifest path and the extension ID.
// This mode handles a single bounded message and never opens the history store.
// Chromium supplies the origin authorized by the user-level host manifest.
let origin = CommandLine.arguments.dropFirst().first ?? ""
let chromium = origin.hasPrefix("chrome-extension://")
if chromium {
    guard CommandLine.arguments.count == 2,
        origin.range(of: #"\Achrome-extension://[a-p]{32}/\z"#, options: .regularExpression) != nil
    else { exit(1) }
}
if chromium || CommandLine.arguments.last == "domains@chrona.local" {
    let input = FileHandle.standardInput
    let header = input.readData(ofLength: 4)
    guard header.count == 4 else { exit(1) }
    let size = Int(header.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
    guard size > 0, size < 1400,
        let message = try? JSONDecoder().decode([String: String].self, from: input.readData(ofLength: size)),
        let packet = message["packet"], packet.utf8.count < 1024, message.count == 1,
        !chromium || packet.hasPrefix("timer.")
    else { exit(1) }
    DistributedNotificationCenter.default().postNotificationName(
        Notification.Name("io.github.thiagomiranda3.Chrona.domain"), object: packet, userInfo: nil,
        deliverImmediately: true)
    let reply = Data("{\"received\":true}".utf8)
    FileHandle.standardOutput.write(withUnsafeBytes(of: UInt32(reply.count)) { Data($0) } + reply)
    exit(0)
}
var initialized = false
while let line = readLine() {
    guard let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) else {
        respond(NSNull(), error: -32700, message: "Parse error")
        continue
    }
    guard let req = json as? Object, req["jsonrpc"] as? String == "2.0", let method = req["method"] as? String
    else {
        respond(NSNull())
        continue
    }
    guard let id = req["id"] else { continue }
    let params = req["params"] as? Object ?? [:]
    switch method {
    case "initialize":
        let requested = params["protocolVersion"] as? String ?? ""
        initialized = true
        respond(
            id,
            result: [
                "protocolVersion": versions.contains(requested) ? requested : versions[0],
                "serverInfo": [
                    "name": "chrona",
                    "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.6.0",
                ],
                "capabilities": ["tools": Object()],
            ])
    case "ping": respond(id, result: [:])
    case _ where !initialized: respond(id, error: -32002, message: "Initialize first")
    case "tools/list":
        let schema: Object = [
            "type": "object", "additionalProperties": false,
            "properties": [
                "days": [
                    "type": "integer", "minimum": 1, "maximum": 3650, "default": 30,
                    "description": "Local calendar days including today",
                ],
                "bundleID": ["type": "string", "description": "Optional exact bundle identifier"],
            ],
        ]
        let tools: [Object] = descriptions.sorted(by: { $0.key < $1.key }).map { name, description in
            [
                "name": name, "description": description, "inputSchema": schema,
                "annotations": ["readOnlyHint": true, "openWorldHint": false, "destructiveHint": false],
            ]
        }
        respond(id, result: ["tools": tools])
    case "tools/call":
        let args = params["arguments"] as? Object ?? [:]
        guard let name = params["name"] as? String, descriptions[name] != nil,
            params["arguments"] == nil || params["arguments"] is Object,
            args.keys.allSatisfy({ ["days", "bundleID"].contains($0) }),
            args["bundleID"] == nil || args["bundleID"] is String,
            args["days"] == nil || (1...3650).contains(args["days"] as? Int ?? 0)
        else {
            respond(id, error: -32602, message: "Invalid tool or arguments")
            continue
        }
        do {
            let data = try JSONSerialization.data(withJSONObject: call(name, args), options: .sortedKeys)
            respond(id, result: ["content": [["type": "text", "text": String(decoding: data, as: UTF8.self)]]])
        } catch {
            respond(
                id,
                result: [
                    "isError": true,
                    "content": [["type": "text", "text": "Open Chrona and enable local MCP access in Settings."]],
                ])
        }
    default: respond(id, error: -32601, message: "Method not found")
    }
}
