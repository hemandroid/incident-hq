import Foundation
@_spi(Testing) import IncidentApple

// Crashes on purpose so the capture test can read the report it leaves behind.
// Usage: IncidentCrashProbe <base path> <signal|nsexception>
let capture = try CrashCapture(basePath: URL(fileURLWithPath: CommandLine.arguments[1]))
try capture.enable()
capture.setCustomData(Data(#"{"app_version":"9.9.9","commit_sha":"abc1234","context":{"breadcrumbs":[{"t":"x","m":"probe"}]}}"#.utf8))

switch CommandLine.arguments[2] {
case "signal":
    UnsafeMutablePointer<Int>(bitPattern: 8)!.pointee = 1
case "nsexception":
    let worker = Thread { _ = NSMutableArray().object(at: 3) }
    worker.name = "inventory-sync"
    worker.start()
    sleep(30)
default:
    FileHandle.standardError.write(Data("unknown mode\n".utf8))
    exit(2)
}
