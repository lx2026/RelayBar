import DocumentReview
import HouseStyle
import MarkdownRendering
import MobileCore
import ReaderCore
import SwiftUI

/// The page viewer's view: a file's own web page, a rendered page with "On this page" beside it on a wide iPad, or the
/// file's text.
struct PageViewerView: View {
  static let contribution = ViewerViewContribution(id: .page) { session, chrome in
    AnyView(PageViewerView(session: session as! DocumentSession, chrome: chrome))
  }
  @ObservedObject var session: DocumentSession
  let chrome: ViewerChrome
  @Environment(\.readerViewerHost) private var host
  @State private var preview: HTMLPreview?
  var body: some View {
    if let host, let doc = session.document {
      if doc.isHTML && !session.source {
        let allowed = host.internet
        let scripts = host.scripts
        Button(
          allowed
            ? "Internet resources allowed · Turn off" : "Allow internet resources for this host",
          action: host.toggleInternet
        ).secondaryText().padding(10)
        if let galleryImage = host.galleryImage {
          Image(decorative: galleryImage, scale: 1).resizable()
        } else {
          ZStack {
            if let preview {
              ServiceWebView(web: preview.web).id(ObjectIdentifier(preview))
            } else {
              ProgressView()
            }
          }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(host.filesGeneration).task(id: [allowed, scripts, host.files != nil]) {
              preview?.web.stopLoading()
              preview = nil
              do {
                let page = try await HTMLPreview(
                  path: host.path, html: doc.source, files: host.files, scripts: scripts,
                  internet: allowed, host: host.host, comments: host.comments, typing: host.typing)
                page.find = host.find
                page.onLink = host.follow
                page.onReady = { web in
                  await host.comments.attach(web, document: doc, literal: false, files: host.files?.reviewFiles)
                }
                try await page.load()
                try Task.checkCancellation()
                preview = page
                chrome.ready()
              } catch { if !Task.isCancelled { host.fail(error.localizedDescription) } }
            }
        }
      } else if let html = doc.html, !session.source {
        GeometryReader { geo in
          HStack(alignment: .top, spacing: 0) {
            #if os(iOS)
              MarkdownView(
                find: host.find, comments: host.comments, typing: host.typing, onReady: { web in
                  await host.comments.attach(web, document: doc, literal: false, files: host.files?.reviewFiles)
                  if let marks = host.marks,
                    !(await host.find.mark(words: marks.words, line: marks.line, document: doc, in: web, literal: false))
                  {
                    session.source = true
                  }
                }, html: html, id: doc.id, path: host.path, files: host.files, position: doc.position,
                token: doc.token, blocks: doc.codeBlocks,
                headings: $session.headings, jump: $session.jump, onLink: host.follow,
                track: {
                  session.currentHeading = $0
                  session.progress = $1
                }, onShown: chrome.ready, save: host.save
              ).id(host.filesGeneration)
            #else
              if let galleryImage = host.galleryImage {
                Image(decorative: galleryImage, scale: 1).resizable().frame(
                  maxWidth: .infinity, maxHeight: .infinity)
              }
            #endif
            if chrome.pad, !chrome.focused, geo.size.width >= 1000, host.hasOutline, !host.galleryOutline {
              Divider()
              host.outline().frame(width: 288)
            }
          }.overlay(alignment: .topTrailing) {
            if chrome.pad && host.galleryOutline {
              host.outline().frame(width: 310, height: 620).background(
                HouseColor.card, in: RoundedRectangle(cornerRadius: 14)
              ).shadow(radius: 6).padding(12)
            }
          }
        }
      } else {
        #if os(iOS)
          let html = plainTextPage(doc.source, form: host.form)
          MarkdownView(
            find: host.find, comments: host.comments, typing: host.typing, literal: true, onReady: { web in
              await host.comments.attach(web, document: doc, literal: true, files: host.files?.reviewFiles)
              if let marks = host.marks {
                _ = await host.find.mark(words: marks.words, line: marks.line, document: doc, in: web, literal: true)
              }
            }, html: html, id: doc.id, path: host.path, files: nil, position: doc.position,
            token: "", blocks: [], headings: .constant([]), jump: .constant(nil), onShown: chrome.ready
          ) { position, excerpt in
            if doc.html == nil { host.save(position, excerpt) }
          }.id(host.filesGeneration)
        #else
          Text(doc.source).font(.body.monospaced())
        #endif
      }
    }
  }
}
