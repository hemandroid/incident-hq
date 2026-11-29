import Foundation

struct CapturedImage: Equatable {
    let base: UInt64
    let size: UInt64
    let name: String
    let arch: String
    let uuid: String?
    /// Apple's own code (OS frameworks, dyld), judged from the full image path.
    var isSystem = false
}

struct CapturedReport {
    let error: String
    let section: String
    let frames: [UInt64]
    let images: [CapturedImage]

    /// The image whose address range holds `pc`, if any.
    func image(containing pc: UInt64) -> CapturedImage? {
        images.first(where: { pc >= $0.base && pc - $0.base < $0.size })
    }

    /// True when the first `count` frames are all in system images: the stack then points at the OS, not at app code.
    /// An unresolved frame counts as not system, so an unknown stack is never called system-only.
    func topFramesAreSystem(_ count: Int) -> Bool {
        let top = frames.prefix(count)
        return !top.isEmpty && top.allSatisfy { pc in
            image(containing: pc)?.isSystem ?? false
        }
    }
}

/// Renders a captured report as the text the server's symbolicator reads: frames with image base and
/// offset, then a `Binary Images:` table keyed by UUID.
enum CrashReportFormatter {
    static func trace(_ report: CapturedReport) -> String {
        var lines = [report.error, "\(report.section):"]
        var used: [CapturedImage] = []
        for (index, pc) in report.frames.enumerated() {
            let head = pad("\(index)", 4)
            guard let image = report.image(containing: pc) else {
                lines.append(head + pad("???", 30) + String(format: " 0x%016llx", pc))
                continue
            }
            if !used.contains(image) { used.append(image) }
            lines.append(head + pad(image.name, 30) + String(format: " 0x%016llx 0x%llx + %llu", pc, image.base, pc - image.base))
        }
        lines += ["", "Binary Images:"]
        for image in used {
            // An image without a UUID cannot be matched to a dSYM, so it is left out.
            guard let uuid = image.uuid else { continue }
            let compact = uuid.lowercased().replacingOccurrences(of: "-", with: "")
            lines.append(String(format: "0x%llx ", image.base) + "\(image.name) \(image.arch) <\(compact)>")
        }
        return lines.joined(separator: "\n")
    }

    /// Pads to `width` and never truncates; a value at or past the width still gets one separating space.
    private static func pad(_ value: String, _ width: Int) -> String {
        value + String(repeating: " ", count: max(width - value.count, 1))
    }
}
