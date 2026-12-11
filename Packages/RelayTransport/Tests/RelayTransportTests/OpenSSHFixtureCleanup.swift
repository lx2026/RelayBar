#if os(macOS)
import OpenSSHTestServer
import Testing

extension OpenSSHFixture {
    func cleanup() {
        for problem in tearDown() { Issue.record(Comment(rawValue: problem)) }
    }
}
#endif
