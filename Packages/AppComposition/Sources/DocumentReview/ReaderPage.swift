import HouseStyle
import WebKit

/// Both readers isolate their scripts from the document. Each app supplies its own file handler and HTML permissions.
@MainActor public enum ReaderPage {
  public static func configuration(typing: PageTyping? = nil, comments: (any WKScriptMessageHandler)? = nil,
                                   scripts: Bool, motion: Bool = true) -> WKWebViewConfiguration {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    config.defaultWebpagePreferences.allowsContentJavaScript = scripts
    config.preferences.javaScriptCanOpenWindowsAutomatically = false
    config.mediaTypesRequiringUserActionForPlayback = .all
    let content = config.userContentController
    typing?.install(in: config)
    if motion {
      content.addUserScript(WKUserScript(source: Motion.pageScript, injectionTime: .atDocumentStart,
                                         forMainFrameOnly: true, in: .defaultClient))
    }
    var tools = [DocumentPageText.script, DocumentFindScript.source]
    if let comments {
      content.add(comments, contentWorld: .defaultClient, name: CommentsScript.message)
      tools.append(CommentsScript.source)
    }
    for script in tools {
      content.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentEnd,
                                         forMainFrameOnly: true, in: .defaultClient))
    }
    return config
  }
}
