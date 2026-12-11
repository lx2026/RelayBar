import Foundation

/// A review written by another client, including a field that must survive editing.
public enum DocumentReviewFixture {
  public static let source = "# Results\n\nRevenue grew this quarter.\n"
  public static let json = Data(#"""
    {"format":"relaybar-comments","version":1,"comments":[{
      "id":"quarter","status":"open","body":"Check the figure.","quote":{"exact":"Revenue grew"},
      "lines":{"start":3,"end":3},"priority":2
    }]}
    """#.utf8)
  /// A comment as RelayBar writes it since a comment records where its passage was in the page's text.
  public static let positioned = Data(#"""
    {
      "format": "relaybar-comments",
      "version": 1,
      "about": "Review comments made in RelayBar on the document below.",
      "document": {
        "name": "results.md",
        "path": "../../results.md"
      },
      "comments": [
        {
          "id": "quarter",
          "created": "2026-12-08T10:00:00Z",
          "status": "open",
          "body": "Check the figure.",
          "quote": {
            "exact": "Revenue grew",
            "prefix": "Results ",
            "suffix": " this quarter."
          },
          "lines": {
            "start": 3,
            "end": 3
          },
          "view": "rendered",
          "position": {
            "start": 8,
            "end": 20,
            "matches": 1,
            "match": 0
          }
        }
      ]
    }

    """#.utf8)
}
