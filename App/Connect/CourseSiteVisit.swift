import Foundation
import Observation
import WebKit

/// One visit to a course site in a window inside the app. The student signs in on the pages of
/// their institution; what is typed there is never read: no script is put into a page and none is
/// run in it. Nothing of the visit is kept once it is over.
///
/// Right after the sign-in, and before the site shows its first page, the visit asks it for a key.
/// With one, courses and files come by themselves. Without one the window goes on as a window: a
/// file that is touched in it still arrives.
@Observable
final class CourseSiteVisit: NSObject {
    enum KeyState: Equatable { case notYet, asked, none, here }

    struct Moment: Identifiable, Equatable {
        let id: Int
        let after: TimeInterval
        let what: String
    }

    let site: CourseSite
    @ObservationIgnored let web: WKWebView
    private(set) var isSignedIn = false
    private(set) var key = KeyState.notYet
    private(set) var reader: CourseSiteReader?
    private(set) var moments: [Moment] = []
    /// The host of the page that is shown, for the student to see where they type.
    private(set) var host: String
    private(set) var isLoading = false
    /// A page was shown whole. Until then the window is white.
    private(set) var hasOpened = false
    /// A file that was touched in the window, on its way out of it.
    @ObservationIgnored var arrived: (URL) -> Void = { _ in }

    @ObservationIgnored private let pass = String(UInt64.random(in: .min ... .max))
    @ObservationIgnored private let began = Date.now
    @ObservationIgnored private var places: [ObjectIdentifier: URL] = [:]

    init(_ site: CourseSite) {
        self.site = site
        host = site.host
        let settings = WKWebViewConfiguration()
        settings.websiteDataStore = .nonPersistent() // closed is signed out
        web = WKWebView(frame: .zero, configuration: settings)
        super.init()
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
    }

    func start() {
        note("התחלה: \(site.host)")
        go(to: site.signIn)
    }

    func end() {
        web.stopLoading()
        web.loadHTMLString("", baseURL: nil)
        reader = nil
    }

    func note(_ what: String) {
        moments.append(Moment(id: moments.count, after: Date.now.timeIntervalSince(began), what: what))
    }

    /// What went wrong, for the list of what happened. The system's own words can hold a file's name, so they stay out.
    nonisolated static func told(_ error: any Error) -> String {
        if let trouble = error as? CourseSiteReader.Trouble { return trouble.told }
        let error = error as NSError
        return "\(error.domain) \(error.code)"
    }

    private func go(to url: URL?) {
        if let url { web.load(URLRequest(url: url)) }
    }

    private func askForKey() {
        (isSignedIn, key) = (true, .asked)
        note("הכניסה הסתיימה. מבקשים מפתח")
        go(to: site.keyPage(pass: pass))
    }

    private func withoutKey(_ why: String) {
        key = .none
        note("אין מפתח: \(why)")
        go(to: site.home)
    }

    private func take(_ answer: URL) {
        guard key == .asked else { return note("מפתח שלא ביקשנו. לא נקרא") }
        guard let found = site.key(in: answer, pass: pass) else { return withoutKey("התשובה לא נקראת") }
        key = .here
        note(found.isSigned ? "מפתח הגיע, והחתימה מתאימה" : "מפתח הגיע, והחתימה לא מתאימה לכתובת")
        reader = CourseSiteReader(site: site, key: found.secret)
        go(to: site.home)
    }

    /// Papers, slides and sheets come out of the window; everything else is shown in it.
    nonisolated static func isFile(_ response: URLResponse) -> Bool {
        let kind = response.mimeType?.lowercased() ?? ""
        if ["application/pdf", "application/msword", "application/vnd."].contains(where: kind.hasPrefix) { return true }
        let how = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased()
        return how?.hasPrefix("attachment") ?? false
    }
}

extension CourseSiteVisit: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { return decisionHandler(.cancel) }
        if url.scheme == CourseSite.scheme {
            decisionHandler(.cancel)
            return take(url)
        }
        // Nothing opens another app from here.
        guard ["https", "about", "blob", "data"].contains(url.scheme) || site.path(of: url) != nil else { return decisionHandler(.cancel) }
        // The site's own sign-in form forgets where it was sent from, so the page it ends on is
        // turned into the key's page here, before it is asked for. A touch on a link is no sign-in.
        if key == .notYet, action.targetFrame?.isMainFrame == true, action.navigationType != .linkActivated, site.isLanding(url) {
            decisionHandler(.cancel)
            return askForKey()
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, decidePolicyFor answer: WKNavigationResponse, decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void) {
        if let url = answer.response.url, answer.isForMainFrame, let status = (answer.response as? HTTPURLResponse)?.statusCode {
            note("\(site.told(url)): \(status)")
            // A page where the key should have been.
            if key == .asked, site.isKeyPage(url) {
                decisionHandler(.cancel)
                return withoutKey("האתר הראה דף במקום")
            }
        }
        decisionHandler(Self.isFile(answer.response) || !answer.canShowMIMEType ? .download : .allow)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { isLoading = true }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { host = webView.url?.host() ?? site.host }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        (isLoading, hasOpened) = (false, true)
        guard let url = webView.url, site.isInside(url) else { return }
        switch key {
        case .notYet: askForKey() // signed in, and led to a page of its own
        case .asked: withoutKey("האתר המשיך לדף אחר")
        case .none, .here: break
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { stopped(by: error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { stopped(by: error) }

    /// The system closed the page, for its memory or a fault of its own: a white window otherwise.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        note("המערכת סגרה את הדף, והוא נטען שוב")
        webView.reload()
    }

    private func stopped(by error: any Error) {
        isLoading = web.isLoading
        let error = error as NSError
        // Another page was asked for meanwhile, or the answer went out as a file: no failure.
        if error.code == NSURLErrorCancelled || error.domain == "WebKitErrorDomain" && error.code == 102 { return }
        note("דף לא נפתח: \(Self.told(error))")
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        isLoading = false
        download.delegate = self
    }
}

extension CourseSiteVisit: WKUIDelegate {
    /// A link that asks for a window of its own opens in this one.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        webView.load(action.request)
        return nil
    }
}

extension CourseSiteVisit: WKDownloadDelegate {
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping @MainActor @Sendable (URL?) -> Void) {
        let place = try? CourseSiteReader.place(for: suggestedFilename)
        places[ObjectIdentifier(download)] = place
        completionHandler(place)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let place = places.removeValue(forKey: ObjectIdentifier(download)) else { return }
        note("קובץ הגיע מהחלון, סוג \(place.pathExtension.lowercased())")
        arrived(place)
    }

    func download(_ download: WKDownload, didFailWithError error: any Error, resumeData: Data?) {
        places[ObjectIdentifier(download)] = nil
        note("קובץ לא הגיע: \(Self.told(error))")
    }
}
