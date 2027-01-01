import Foundation

/// The two addresses the app talks to. The password can go to the second one only.
struct Site: Sendable {
    var roster: URL
    var login: URL

    static let ram = Site(roster: URL(string: "https://crewaccess.ram.jepphost.com/access/rs/crew/roster/v1")!, login: URL(string: "https://adfs.royalairmaroc.com/")!)

    static var current: Site {
        #if DEBUG
        // The automatic tests sign in to a made-up portal on the same Mac.
        if let roster = UserDefaults.standard.url(argument: "rosterURL"), let login = UserDefaults.standard.url(argument: "loginURL") { return Site(roster: roster, login: login) }
        #endif
        return ram
    }

    func isPortal(_ url: URL?) -> Bool { Self.same(url, roster) }
    func isLogin(_ url: URL?) -> Bool { Self.same(url, login) }
    func trusts(_ url: URL?) -> Bool { isPortal(url) || isLogin(url) }

    private static func same(_ a: URL?, _ b: URL) -> Bool {
        guard let a else { return false }
        return a.scheme?.lowercased() == b.scheme && a.host()?.lowercased() == b.host() && (a.port ?? 443) == (b.port ?? 443) && a.user() == nil
    }
}

#if DEBUG
private extension UserDefaults {
    func url(argument: String) -> URL? { string(forKey: argument).flatMap(URL.init(string:)) }
}
#endif

struct Login: Codable, Equatable {
    var user: String
    var password: String
    /// RAM refused it. It is never sent again.
    var refused = false
}

enum PortalError: Error, Equatable {
    case offline, slow, unavailable, refused(String), signedOut, needsYou, unreadable, empty
}

struct WebForm: Equatable {
    var action: URL
    var fields: [[String]]
}

enum WebPage: Equatable {
    /// A form that only passes you from one site to the other.
    case relay(WebForm)
    case login(WebForm, error: String)
    case other

    init(_ html: String, at url: URL) {
        self = .other
        for form in Self.forms(html) {
            let names = Set(form.inputs.compactMap { $0["name"] })
            guard let action = URL(string: form.action.isEmpty ? url.absoluteString : form.action, relativeTo: url)?.absoluteURL else { continue }
            let hidden = form.inputs.filter { $0["type"]?.lowercased() == "hidden" && $0["name"] != nil && !["UserName", "Password"].contains($0["name"]) }
            let web = WebForm(action: action, fields: hidden.map { [$0["name"]!, $0["value"] ?? ""] })
            if names.contains("SAMLRequest") || names.contains("SAMLResponse") {
                self = .relay(web)
                return
            }
            if names.contains("UserName"), names.contains("Password") {
                self = .login(web, error: Self.errorText(html))
                return
            }
        }
    }

    private static let tag = try! NSRegularExpression(pattern: #"<(/?form|input)\b((?:"[^"]*"|'[^']*'|[^'">])*)>"#, options: .caseInsensitive)
    private static let attribute = try! NSRegularExpression(pattern: #"([a-zA-Z_:][-\w:.]*)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+)))?"#)
    private static let error = try! NSRegularExpression(pattern: #"id\s*=\s*["']errorText["'][^>]*>(.*?)</"#, options: [.caseInsensitive, .dotMatchesLineSeparators])
    private static let entity = try! NSRegularExpression(pattern: "&(#[xX][0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+);")

    private static func forms(_ html: String) -> [(action: String, inputs: [[String: String]])] {
        var forms: [(action: String, inputs: [[String: String]])] = []
        var open = false
        for match in tag.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            let name = html.part(match, 1).lowercased(), values = attributes(html.part(match, 2))
            switch name {
            case "form": forms.append((values["action"] ?? "", [])); open = true
            case "/form": open = false
            default: if open { forms[forms.count - 1].inputs.append(values) }
            }
        }
        return forms
    }

    private static func attributes(_ text: String) -> [String: String] {
        attribute.matches(in: text, range: NSRange(text.startIndex..., in: text)).reduce(into: [:]) { found, match in
            let name = text.part(match, 1).lowercased()
            if found[name] == nil { found[name] = plain((2...4).lazy.map { text.part(match, $0) }.first { !$0.isEmpty } ?? "") }
        }
    }

    private static func errorText(_ html: String) -> String {
        guard let match = error.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)) else { return "" }
        let words = plain(html.part(match, 1).replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression))
        return String(words.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
    }

    /// Turns "&amp;" and "&#61;" back into the characters they stand for.
    static func plain(_ text: String) -> String {
        var result = "", from = text.startIndex
        for match in entity.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            let whole = Range(match.range, in: text)!, code = text.part(match, 1)
            result += text[from..<whole.lowerBound]
            from = whole.upperBound
            let number = code.hasPrefix("#x") || code.hasPrefix("#X") ? UInt32(code.dropFirst(2), radix: 16) : code.hasPrefix("#") ? UInt32(code.dropFirst()) : nil
            if let scalar = number.flatMap(Unicode.Scalar.init) {
                result.unicodeScalars.append(scalar)
            } else {
                result += ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " "][code] ?? String(text[whole])
            }
        }
        return result + text[from...]
    }
}

private extension String {
    func part(_ match: NSTextCheckingResult, _ index: Int) -> String {
        Range(match.range(at: index), in: self).map { String(self[$0]) } ?? ""
    }
}

/// Signs in to the crew portal the way a browser does, following the forms between the portal and RAM's sign-in page.
final class Portal: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    let site: Site
    private let cookies: HTTPCookieStorage
    private var session: URLSession!

    init(site: Site = .current) {
        self.site = site
        let setup = URLSessionConfiguration.ephemeral
        setup.timeoutIntervalForRequest = 30
        setup.httpMaximumConnectionsPerHost = 6
        setup.requestCachePolicy = .reloadIgnoringLocalCacheData
        setup.httpAdditionalHeaders = ["User-Agent": "RAMRoster/1.0", "Accept": "text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.8"]
        cookies = setup.httpCookieStorage!
        super.init()
        session = URLSession(configuration: setup, delegate: self, delegateQueue: nil)
    }

    /// Takes over a session opened by hand on RAM's own page.
    func add(_ cookie: HTTPCookie) { cookies.setCookie(cookie) }

    // The app never follows a link away from the portal and the sign-in page.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? {
        site.trusts(request.url) ? request : nil
    }

    func fetch(_ login: Login?) async throws -> Roster {
        var page = try await rosterPage()
        var sent = false, returns = 0
        for _ in 0..<12 {
            if site.isPortal(page.url), let first = page.body.first(where: { !$0.isWhitespace && $0 != "\u{feff}" }), first == "{" || first == "[" {
                guard let roster = try? Roster(portal: Data(page.body.trimmingCharacters(in: CharacterSet(charactersIn: "\u{feff}")).utf8)) else { throw PortalError.unreadable }
                if roster.duties.isEmpty { throw PortalError.empty }
                return roster
            }
            switch WebPage(page.body, at: page.url) {
            case .relay(let form) where site.trusts(form.action):
                page = try await send(form.action, form.fields)
            case .login(let form, let error) where site.isLogin(page.url) && site.isLogin(form.action):
                // One attempt only: insisting with a wrong password could lock the RAM account.
                if sent { throw PortalError.refused(error) }
                guard let login else { throw PortalError.signedOut }
                if login.refused { throw PortalError.refused("") }
                sent = true
                page = try await send(form.action, form.fields + [["UserName", login.user], ["Password", login.password]])
            case .other where site.isPortal(page.url) && returns < 2:
                // Signed in, but on another page of the portal.
                returns += 1
                page = try await rosterPage()
            default:
                throw PortalError.needsYou
            }
        }
        throw PortalError.needsYou
    }

    // MARK: Reports

    /// The forms on the Reports page of the portal.
    func reportForms(_ login: Login?) async throws -> [ReportForm] {
        let json = try await self.json(URLRequest(url: reports("reporttemplates")), login)
        guard let forms = ReportForm.read(json) else { throw PortalError.unreadable }
        return forms
    }

    /// Has the portal write a report, then reads it.
    func report(_ form: Data, _ login: Login?) async throws -> String {
        var request = URLRequest(url: reports("generatereports"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = form
        let json = try await self.json(request, login)
        guard let address = json["uri"] as? String, let url = URL(string: address, relativeTo: site.roster)?.absoluteURL, site.isPortal(url) else { throw PortalError.unreadable }
        return try await load(URLRequest(url: url)).body
    }

    private func reports(_ name: String) -> URL { URL(string: "/access/rs/reportmanager/v1/\(name)", relativeTo: site.roster)!.absoluteURL }

    /// A closed session answers with a web page instead. Then the app signs in once and asks again.
    private func json(_ request: URLRequest, _ login: Login?) async throws -> [String: Any] {
        func ask() async throws -> [String: Any]? {
            var call = request
            call.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
            call.setValue("application/json", forHTTPHeaderField: "Accept")
            if call.httpMethod == "POST" {
                // The portal gives this code out at sign-in and refuses a form that does not bring it back. Its own page does the same.
                if code == nil { _ = try await load(URLRequest(url: URL(string: "/access/rs/portal/userdata", relativeTo: site.roster)!.absoluteURL)) }
                call.setValue(code, forHTTPHeaderField: "X-XSRF-TOKEN")
            }
            return try JSONSerialization.jsonObject(with: Data(await load(call).body.utf8)) as? [String: Any]
        }
        func answer() async throws -> [String: Any]? {
            do { return try await ask() } catch let error as PortalError { throw error } catch { return nil }
        }
        if let json = try await answer() { return json }
        _ = try await fetch(login)
        guard let json = try await answer() else { throw PortalError.unreadable }
        return json
    }

    private var code: String? { cookies.cookies(for: site.roster)?.first { $0.name == "XSRF-TOKEN" }?.value }

    private func rosterPage() async throws -> (url: URL, body: String) { try await load(URLRequest(url: site.roster)) }

    private func send(_ url: URL, _ fields: [[String]]) async throws -> (url: URL, body: String) {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(Self.encoded(fields).utf8)
        return try await load(request)
    }

    static func encoded(_ fields: [[String]]) -> String {
        let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._*")
        return fields.map { $0.map { $0.addingPercentEncoding(withAllowedCharacters: safe)! }.joined(separator: "=") }.joined(separator: "&")
    }

    private func load(_ request: URLRequest) async throws -> (url: URL, body: String) {
        do {
            let (data, response) = try await session.data(for: request)
            if let answer = response as? HTTPURLResponse, answer.statusCode >= 500 { throw PortalError.unavailable }
            return (response.url ?? request.url!, String(decoding: data, as: UTF8.self))
        } catch let error as URLError {
            throw error.code == .timedOut ? PortalError.slow : PortalError.offline
        }
    }
}
