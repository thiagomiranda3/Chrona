import Foundation

/// Export-only link bound to the exact balance and ledger the user reviewed.
public struct InvoiceCheckout: Equatable, Sendable {
    public let invoice: Invoice
    public let provider: String
    public let url: String
    public let includeReference: Bool
    public var destination: String {
        includeReference ? url + "?client_reference_id=" + invoice.checkoutReference : url
    }

    public init(_ url: String, for invoice: Invoice, includeReference: Bool = false) throws {
        guard invoice.valid, !invoice.paid, invoice.outstanding > 0, url.utf8.count < 240 else {
            throw BillingError.invalid
        }
        if url.range(of: #"\Ahttps://buy\.stripe\.com/[A-Za-z0-9]{6,180}\z"#, options: .regularExpression) != nil {
            provider = "Stripe"
        } else if url.range(of: #"\Ahttps://square\.link/u/[A-Za-z0-9_-]{4,180}\z"#, options: .regularExpression)
            != nil
        {
            provider = "Square"
        } else {
            throw BillingError.invalid
        }
        self.includeReference = includeReference && provider == "Stripe"
        self.invoice = invoice
        self.url = url
    }
}

extension ClientStatement {
    /// An offline snapshot of one statement. No tasks, rates, workspace name or ledger identifiers.
    public func portal(
        portuguese pt: Bool, projects: Bool = false, payments: Bool = false,
        checkouts: [InvoiceCheckout] = [], preview: Bool = false,
        at now: Date = .now, zone: TimeZone = .current
    ) throws -> String {
        guard !invoices.isEmpty,
            invoices.allSatisfy({
                $0.valid && $0.client == id.client && $0.workspace == id.workspace && $0.currency == id.currency
            })
        else { throw BillingError.invalid }
        guard Set(invoices.map(\.id)).count == invoices.count,
            Set(checkouts.map { $0.invoice.id }).count == checkouts.count,
            Set(checkouts.map(\.url)).count == checkouts.count
        else { throw BillingError.invalid }
        let links = Dictionary(uniqueKeysWithValues: checkouts.map { ($0.invoice.id, $0) })
        guard checkouts.allSatisfy({ invoices.contains($0.invoice) }) else { throw BillingError.stale }
        let locale = Locale(identifier: pt ? "pt_BR" : "en_US")
        let day = DateFormatter()
        day.locale = locale
        day.calendar = Calendar(identifier: .gregorian)
        day.timeZone = zone
        day.dateStyle = .medium
        let month = DateFormatter()
        month.locale = locale
        month.calendar = day.calendar
        month.timeZone = zone
        month.setLocalizedDateFormatFromTemplate("MMM yyyy")
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        func t(_ english: String, _ portuguese: String) -> String { pt ? portuguese : english }
        func escape(_ text: String) -> String {
            text.replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
                .replacingOccurrences(of: "\"", with: "&quot;")
                .replacingOccurrences(of: "'", with: "&#39;")
        }
        func money(_ value: Decimal) -> String {
            escape(value.formatted(.currency(code: id.currency).locale(locale)))
        }
        func metric(_ title: String, _ value: Decimal) -> String {
            "<div><small>\(title)</small><strong>\(money(value))</strong></div>"
        }
        let due = t("Outstanding", "Em aberto")
        let receivedLabel = t("Received", "Recebido")
        let title = t("Client statement", "Extrato do cliente")
        let hours = invoices.flatMap(\.lines).reduce(0.0) { $0 + $1.seconds } / 3600
        let hourCount = hours.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
        let groups = Dictionary(grouping: invoices) { cal.dateInterval(of: .month, for: $0.date)!.start }
        let chart = groups.keys.sorted().suffix(12).map { key in
            (date: key, amount: groups[key]!.reduce(Decimal.zero) { $0 + $1.total })
        }
        let peak = chart.map(\.amount).max() ?? 0
        var bars = ""
        for mark in chart {
            let percentage = peak > 0 ? NSDecimalNumber(decimal: mark.amount * 100 / peak).intValue : 0
            bars += """
                <div class="bar"><span>\(escape(month.string(from:mark.date)))</span>
                <div aria-hidden="true"><i style="width:\(percentage)%"></i></div>
                <b>\(money(mark.amount))</b></div>
                """
        }
        var list = ""
        for invoice in invoices {
            let code = String(invoice.id.uuidString.prefix(8))
            let status =
                invoice.paid
                ? t("Paid", "Paga") : invoice.received > 0 ? t("Partial", "Parcial") : t("Open", "Aberta")
            list += """
                <details\(links[invoice.id] == nil ? "" : " open")><summary><span>#\(code)</span> <time>\(escape(day.string(from:invoice.date)))</time>
                <em class="\(invoice.paid ? "paid" : "due")">\(status)</em><b>\(money(invoice.total))</b></summary>
                <div class="row"><span>\(receivedLabel)</span><b>\(money(invoice.received))</b></div>
                <div class="row"><span>\(due)</span><b>\(money(invoice.outstanding))</b></div>
                """
            if let link = links[invoice.id] {
                let label = t("Pay via ", "Pagar via ") + link.provider + " ↗"
                if preview {
                    list += "<span class=\"pay\">\(label) · \(t("Preview","Prévia"))</span>"
                } else {
                    list += """
                        <a class="pay" href="\(escape(link.destination))" target="_blank" rel="noopener noreferrer nofollow" referrerpolicy="no-referrer">\(label)</a>
                        """
                }
                list += """
                    <p>\(t("External website. Before paying, confirm the recipient, amount and currency, and check that this balance is still due.", "Site externo. Antes de pagar, confirme o destinatário, o valor e a moeda e verifique se o saldo ainda está em aberto."))</p>
                    """
            }
            if projects {
                for line in invoice.lines {
                    let h = (line.seconds / 3600).formatted(
                        .number.precision(.fractionLength(0...2)).locale(locale))
                    list +=
                        "<div class=\"row\"><span>\(escape(line.project)) · \(h) h</span><b>\(money(line.amount))</b></div>"
                }
            }
            if payments {
                for item in (invoice.payments ?? []).sorted(by: { $0.date > $1.date }) {
                    list +=
                        "<div class=\"row\"><span>\(t("Payment","Pagamento")) · \(escape(day.string(from:item.date)))</span><b>\(money(item.amount))</b></div>"
                }
                if invoice.paid && invoice.payments == nil {
                    list += "<p>\(t("Payment date unavailable.","Data de pagamento indisponível."))</p>"
                }
            }
            list += "</details>"
        }
        return """
            <!doctype html><html lang="\(pt ? "pt-BR":"en")"><head><meta charset="utf-8">
            <meta name="viewport" content="width=device-width,initial-scale=1">
            <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
            <title>\(title) · Chrona</title>
            <style>
            *{box-sizing:border-box}body{margin:0;background:#f2f5f8;color:#1a2b40;font:15px/1.5 -apple-system,BlinkMacSystemFont,sans-serif;font-variant-numeric:tabular-nums}
            main{width:min(880px,94%);margin:24px auto}header,section{padding:24px;border-radius:20px}
            header{background:#102943;color:white}small,footer,p,time{color:#52677c}header small{color:#bfdbf1}
            h1{font-size:clamp(22px,4vw,34px);margin:6px 0 18px}h2{font-size:18px;margin:0 0 16px}
            h1,span,b,strong{overflow-wrap:anywhere}section{background:white;margin:14px 0;border:1px solid #e2e9ee}
            .totals{display:grid;gap:14px;grid-template-columns:repeat(3,1fr)}strong{display:block;font-size:clamp(18px,2.8vw,23px)}
            .totals div:first-child strong{color:#61e3c5}.bar{display:grid;grid-template-columns:100px 1fr minmax(110px,auto);gap:14px;align-items:center}
            .bar div,i{border-radius:6px;height:10px;display:block}.bar div{background:#edf2f6}i{background:#297b77}
            .row,.bar{padding:6px 0}.row{display:flex;justify-content:space-between;gap:16px;color:#475a71}
            details{border-top:1px solid #dbe4eb;break-inside:avoid}summary{display:grid;grid-template-columns:1em 1fr 1.2fr .7fr 1fr;align-items:center;gap:10px;padding:14px 0;cursor:pointer}
            summary::-webkit-details-marker{display:none}summary:before{content:"+";color:#196c61;font-size:19px}details[open] summary:before{content:"−"}
            summary span{font-weight:600}b{text-align:right}em{font-size:13px;font-style:normal;font-weight:600;border-radius:16px;padding:3px 10px;justify-self:start}
            .pay{display:inline-block;padding:9px 15px;border-radius:10px;background:#11655d;color:white;text-decoration:none;font-weight:600;margin-top:8px}
            a.pay:focus-visible{outline:3px solid #172d42;outline-offset:3px}.pay+p{font-size:14px;margin:10px 0 16px}
            .due{background:#fff0da;color:#86500c}.paid{background:#dff5ed;color:#116655}footer{text-align:center;font-size:13px}
            @media(max-width:590px){header,section{padding:16px}.totals{grid-template-columns:1fr}.totals div{display:flex;justify-content:space-between;align-items:center;gap:12px}.bar{grid-template-columns:80px 1fr auto}summary{grid-template-columns:1em 1fr 1fr}summary time,summary b{justify-self:end}em{grid-column:2}}
            @media print{body{background:white}main{margin:0;width:100%}header,header small,.totals div:first-child strong{background:white;color:#102943}details::details-content{content-visibility:visible}}
            </style></head>
            <body><main><header><small>Chrona &nbsp; / &nbsp; \(title) · \(escape(id.currency))</small>
            <h1>\(escape(id.client))</h1><div class="totals">
            \(metric(due,outstanding))\(metric(t("Billed","Faturado"),billed))\(metric(receivedLabel,received))</div></header>
            <section><h2>\(t("Billed by month","Faturado por mês"))</h2>\(bars)
            <small>\(t("Latest 12 months with invoices","Últimos 12 meses com faturas"))</small></section>
            <section><h2>\(t("Invoices","Faturas")) · \(invoices.count) · \(hourCount) h</h2>\(list)</section>
            <footer>\(t("Offline copy as of","Cópia offline de")) \(escape(day.string(from:now))) · \(t("All dates","Todas as datas"))</footer></main></body></html>
            """
    }
}
