import Darwin
import Foundation

/// The work this process has done, counted two ways: instructions retired, which a slowed processor or a Mac asleep
/// does not change, and processor time, which both do.
struct ProcessorWork {
  let instructions: UInt64
  let time: Duration

  static func now() -> ProcessorWork {
    var info = rusage_info_v4()
    let read = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
    }
    precondition(read == 0, "proc_pid_rusage failed")
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    func duration(_ time: timeval) -> Duration { .seconds(time.tv_sec) + .microseconds(time.tv_usec) }
    return ProcessorWork(instructions: info.ri_instructions, time: duration(usage.ru_utime) + duration(usage.ru_stime))
  }

  /// Whether this machine counts instructions at all; a virtual Mac reports none.
  static var counted: Bool { now().instructions > 0 }

  static func - (later: ProcessorWork, earlier: ProcessorWork) -> ProcessorWork {
    ProcessorWork(instructions: later.instructions - earlier.instructions, time: later.time - earlier.time)
  }
}

extension ProcessorWork {
  /// Instructions this Mac retires in a millisecond of processor time awake and at full speed on File Search's
  /// queries: measured at 10.3 to 12.0 million (Task 120's verification record), taken at the low end, so a budget in
  /// instructions is no looser than the same budget in milliseconds was on this Mac awake.
  static let instructionsPerMillisecond: UInt64 = 10_000_000

  /// A target in milliseconds of processor time as instructions, which a slowed processor does not change.
  static func instructions(within limit: Duration) -> UInt64 {
    let (seconds, attoseconds) = limit.components
    return UInt64(seconds) * 1_000 * instructionsPerMillisecond
      + UInt64(attoseconds / 1_000_000_000_000_000) * instructionsPerMillisecond
  }
}
