import HouseStyle
import SwiftUI

/// One passage for the editor and list, with a compact style for the Mac sidebar.
public struct CommentPassage: View {
  let text: String
  let lines: Int
  let compact: Bool

  public init(text: String, lines: Int = 3, compact: Bool = false) {
    self.text = text; self.lines = lines; self.compact = compact
  }

  public var body: some View {
    Group {
      if compact { Text(text).italic().font(.system(size: 12)) }
      else { Text(text).italic().mobileFont(15) }
    }
    .foregroundStyle(HouseColor.muted).lineLimit(lines).multilineTextAlignment(.leading)
    .fixedSize(horizontal: false, vertical: !compact)
    .padding(.leading, compact ? 8 : 12).frame(maxWidth: .infinity, alignment: .leading)
    .overlay(alignment: .leading) {
      Capsule().fill(HouseColor.amber.opacity(compact ? 0.7 : 1)).frame(width: compact ? 2 : 3)
    }
    .accessibilityLabel("Passage: \(text)")
  }
}

public struct CommentReplies: View {
  let replies: [CommentReply]
  let compact: Bool
  let formatDate: (Date) -> String

  public init(_ replies: [CommentReply], compact: Bool = false, formatDate: @escaping (Date) -> String) {
    self.replies = replies; self.compact = compact; self.formatDate = formatDate
  }

  public var body: some View {
    ForEach(Array(replies.enumerated()), id: \.offset) { _, reply in
      VStack(alignment: .leading, spacing: compact ? 2 : 3) {
        let header = Text(CommentPageReport.replyHeader(for: reply, formatDate: formatDate))
        Group {
          if compact { header.font(.system(size: 11, weight: .medium)) }
          else { header.mobileFont(13) }
        }.foregroundStyle(HouseColor.muted)
        if compact {
          Text(String(reply.body.prefix(CommentsFile.maximumBody))).font(.system(size: 12))
            .foregroundStyle(HouseColor.ink).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        } else { Text(reply.body).mobileFont(15) }
      }
      .padding(.leading, compact ? 10 : 12)
      .overlay(alignment: .leading) { Rectangle().fill(HouseColor.line).frame(width: compact ? 1 : 2) }
    }
  }
}
