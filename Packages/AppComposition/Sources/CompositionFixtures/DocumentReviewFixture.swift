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
}
