import SwiftUI
import WebKit

/// 阿里云滑块验证码：WKWebView 加载 captcha.html，
/// 票据经 arccap:// scheme 回传（与安卓版同一通道思路）。
struct CaptchaView: UIViewRepresentable {
    var onTicket: (String) -> Void
    var onError: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        let web = WKWebView(frame: .zero, configuration: cfg)
        web.navigationDelegate = context.coordinator
        web.scrollView.isScrollEnabled = false
        if let url = Bundle.main.url(forResource: "captcha", withExtension: "html"),
           var html = try? String(contentsOf: url, encoding: .utf8) {
            html = html.replacingOccurrences(of: "__CID__", with: ApiConfig.captchaId)
            // baseURL 给 alicaptcha 域，保证 SDK 脚本与 load 接口同源策略可过
            web.loadHTMLString(html, baseURL: URL(string: "https://captcha.alicaptcha.com/"))
        } else {
            onError("滑块页面文件缺失")
        }
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let parent: CaptchaView
        init(_ p: CaptchaView) { parent = p }

        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url,
                  url.scheme == "arccap" else {
                decisionHandler(.allow)
                return
            }
            decisionHandler(.cancel)
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let d = comps?.queryItems?.first(where: { $0.name == "d" })?.value ?? ""
            if url.host == "r",
               let data = d.data(using: .utf8),
               let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
               let ticket = obj["ticket"] as? String, !ticket.isEmpty {
                parent.onTicket(ticket)
            } else if url.host == "log" {
                let m = comps?.queryItems?.first(where: { $0.name == "m" })?.value ?? ""
                parent.onError("滑块：\(m)")
            }
        }
    }
}
