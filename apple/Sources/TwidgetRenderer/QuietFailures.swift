import Foundation
import os

// Work whose failure does not change what happens next: the failure goes to the log, with the domain and the code of the
// error only (descriptions carry paths and names). Where the caller can do something about it, use `do`/`catch`.

func attempt(_ what: StaticString, file: StaticString = #fileID, line: UInt = #line, _ work: () throws -> Void) {
    do {
        try work()
    } catch {
        logFailure(what, error, file: file, line: line)
    }
}

func logFailure(_ what: StaticString, _ error: any Error, file: StaticString = #fileID, line: UInt = #line) {
    let error = error as NSError
    let text = "could not \(what) at \(file):\(line): \(error.domain) \(error.code)"
    os.Logger(subsystem: "failure", category: "quiet").error("\(text, privacy: .public)")
}
