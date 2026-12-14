import Foundation
import Observation
import ShahidCore

/// Information about films and questions about the current one.
@MainActor
@Observable
final class CompanionModel {
    var title = ""
    /// Only use what has already been played.
    var spoilerFree = true
    var question = ""
    private(set) var summary = ""
    private(set) var pageTitle = ""
    private(set) var pageURL: URL?
    private(set) var answer = ""
    private(set) var busy = false

    private struct SearchResponse: Decodable {
        struct Query: Decodable {
            struct Item: Decodable { var title: String }
            var search: [Item]
        }
        var query: Query
    }

    private struct SummaryResponse: Decodable {
        var title: String
        var extract: String?
    }

    /// Looks the title up on Wikipedia. Nothing but the search words is sent.
    func lookUp() {
        let words = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, !busy else { return }
        busy = true
        summary = ""
        pageURL = nil
        Task {
            defer { busy = false }
            let language = Translator.detect([words]) == "ar" || AppState.isArabic ? "ar" : "en"
            var components = URLComponents(string: "https://\(language).wikipedia.org/w/api.php")!
            components.queryItems = [
                .init(name: "action", value: "query"), .init(name: "list", value: "search"),
                .init(name: "srsearch", value: words), .init(name: "srlimit", value: "1"),
                .init(name: "format", value: "json")
            ]
            do {
                let (data, _) = try await URLSession.shared.data(from: components.url!)
                guard let first = try JSONDecoder().decode(SearchResponse.self, from: data).query.search.first,
                      let name = first.title.replacingOccurrences(of: " ", with: "_")
                        .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                      let url = URL(string: "https://\(language).wikipedia.org/api/rest_v1/page/summary/\(name)")
                else {
                    summary = AppState.isArabic ? "لا توجد نتيجة" : "No result"
                    return
                }
                let (page, _) = try await URLSession.shared.data(from: url)
                let result = try JSONDecoder().decode(SummaryResponse.self, from: page)
                pageTitle = result.title
                summary = result.extract ?? ""
                pageURL = URL(string: "https://\(language).wikipedia.org/wiki/\(name)")
            } catch {
                summary = AppState.isArabic ? "تعذّر الوصول إلى ويكيبيديا" : "Wikipedia could not be reached"
            }
        }
    }

    func recap() {
        ask(AppState.isArabic ? "لخّص ما حدث حتى الآن" : "Summarise what has happened so far")
    }

    func ask(_ text: String) {
        let app = AppState.shared
        let asked = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !asked.isEmpty, !busy else { return }
        var context = app.subtitles.transcriptSoFar(position: app.player.position, limit: 4000)
        if !spoilerFree, !summary.isEmpty { context = summary + "\n\n" + context }
        if context.isEmpty {
            answer = AppState.isArabic ? "أحتاج ترجمة للفيديو لأعرف ما حدث. أنشئها من شاشة السينما."
                : "I need subtitles to know what happened. Create them in Cinema."
            return
        }
        busy = true
        answer = ""
        let rules = spoilerFree
            ? "Answer only from the context, which is the film up to now. Never reveal or guess what happens later."
            : "Answer from the context. Say when you do not know."
        Task {
            defer { busy = false }
            do {
                answer = try await LocalModel.reply(to: asked, context: context, instructions: rules)
            } catch {
                answer = AppState.isArabic ? "النموذج المحلي غير متاح على هذا الجهاز الآن"
                    : "The on-device model is not available right now"
            }
        }
    }
}
