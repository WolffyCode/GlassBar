import Foundation
import OSLog

/// Log channels for the app.
///
/// Messages go to the unified log (`log stream --predicate 'subsystem == "com.wolffycode.glassbar"' --level info`).
/// With the environment variable `GLASSBAR_TRACE=1` they are also written to stderr, which is handy
/// when launching the executable from a terminal or a script.
///
/// The detailed trace (`info`) is built and written only in Debug builds or with `GLASSBAR_TRACE=1`: a Release
/// build reads the menu bar without describing every item each time. Errors and notices are always logged.
enum Log {
    private static let subsystem = "com.wolffycode.glassbar"
    private static let traceToStderr = ProcessInfo.processInfo.environment["GLASSBAR_TRACE"] == "1"
    #if DEBUG
    static let isTracing = true
    #else
    static let isTracing = traceToStderr
    #endif

    static let app = Channel(subsystem: subsystem, category: "app")
    static let engine = Channel(subsystem: subsystem, category: "engine")
    static let panel = Channel(subsystem: subsystem, category: "panel")
    static let accessibility = Channel(subsystem: subsystem, category: "accessibility")

    final class Channel {
        private let logger: Logger
        private let name: String

        init(subsystem: String, category: String) {
            logger = Logger(subsystem: subsystem, category: category)
            name = category
        }

        /// The message is not even put together unless the trace is on.
        func info(_ message: @autoclosure () -> String) {
            guard Log.isTracing else { return }
            let message = message()
            logger.info("\(message, privacy: .public)")
            if Log.traceToStderr {
                FileHandle.standardError.write(Data("[\(name)] \(message)\n".utf8))
            }
        }

        /// For the few facts that decide what GlassBar does by itself, such as how it was started: always logged.
        func notice(_ message: String) {
            logger.notice("\(message, privacy: .public)")
            if Log.traceToStderr {
                FileHandle.standardError.write(Data("[\(name)] \(message)\n".utf8))
            }
        }

        func error(_ message: String) {
            logger.error("\(message, privacy: .public)")
            if Log.traceToStderr {
                FileHandle.standardError.write(Data("[\(name)] ERROR \(message)\n".utf8))
            }
        }
    }
}
