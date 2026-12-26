import SafariServices

final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let item = context.inputItems.first as? NSExtensionItem
        let message = item?.userInfo?[SFExtensionMessageKey] as? [String: String]
        if let packet = message?["packet"], packet.utf8.count < 1024 {
            DistributedNotificationCenter.default().postNotificationName(
                Notification.Name("io.github.thiagomiranda3.Chrona.domain"), object: packet, userInfo: nil,
                deliverImmediately: true)
        }
        let reply = NSExtensionItem()
        reply.userInfo = [SFExtensionMessageKey: ["received": true]]
        context.completeRequest(returningItems: [reply])
    }
}
