import Foundation

// A helper can quit between the liveness check and write. Scope EPIPE
// handling to this descriptor so a disconnect cannot terminate the UI.
func helperPipe() throws -> Pipe {
    let pipe = Pipe()
    guard fcntl(pipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) == 0 else {
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
    return pipe
}
