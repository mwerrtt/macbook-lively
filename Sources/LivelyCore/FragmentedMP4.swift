import Foundation

/// The start of a fragmented MP4, as YouTube serves it: a header, then an index (`sidx`) that says
/// which bytes hold which seconds. With it, a part of a long video can be fetched on its own.
public struct FragmentedMP4: Sendable {
    public struct Fragment: Equatable, Sendable {
        public var bytes: Range<Int64>
        public var seconds: Range<Double>
    }

    /// Everything before the index, with the full video's length taken out.
    public let header: Data
    public let fragments: [Fragment]

    /// Nil when the bytes aren't a fragmented MP4 with one complete, flat index.
    public init?(start data: Data) {
        let data = Data(data)
        var headerEnd: Int?, found: [Fragment]?
        for box in Box.list(in: data, 0..<data.count) {
            if box.type == "moov", box.range.upperBound <= data.count { headerEnd = box.range.upperBound }
            if box.type == "sidx", box.range.upperBound <= data.count {
                found = Self.index(data, box)
                break
            }
            if box.type == "moof" || box.type == "mdat" { break }
        }
        guard let headerEnd, let found, !found.isEmpty else { return nil }
        var header = Data(data[0..<headerEnd])
        guard Self.clearLengths(&header, 0..<header.count) else { return nil }
        self.header = header
        fragments = found
    }

    /// The fragments that cover a time range, or nil when it lies outside the video.
    public func covering(_ seconds: ClosedRange<Double>) -> ArraySlice<Fragment>? {
        guard let first = fragments.lastIndex(where: { $0.seconds.lowerBound <= seconds.lowerBound }),
              fragments[first].seconds.upperBound > seconds.lowerBound,
              let last = fragments.lastIndex(where: { $0.seconds.lowerBound < seconds.upperBound }), last >= first else { return nil }
        return fragments[first...last]
    }

    /// Makes the first fragment in the file start at zero, so that the part stands on its own.
    public static func rebase(_ file: URL) throws {
        let handle = try FileHandle(forUpdating: file)
        defer { try? handle.close() }
        let end = try handle.seekToEnd()
        var position: UInt64 = 0, base: UInt64?
        while position + 8 <= end {
            try handle.seek(toOffset: position)
            guard let start = try handle.read(upToCount: 16), let box = Box(start, at: 0),
                  position + UInt64(box.range.count) <= end else { throw CocoaError(.fileReadCorruptFile) }
            if box.type == "moof" {
                try handle.seek(toOffset: position)
                guard var moof = try handle.read(upToCount: box.range.count), moof.count == box.range.count else { throw CocoaError(.fileReadCorruptFile) }
                for traf in Box.list(in: moof, box.body) where traf.type == "traf" {
                    for tfdt in Box.list(in: moof, traf.body) where tfdt.type == "tfdt" {
                        let at = tfdt.body.lowerBound, wide = moof[at] == 1
                        guard tfdt.body.count >= (wide ? 12 : 8) else { throw CocoaError(.fileReadCorruptFile) }
                        let time = wide ? moof.number(at + 4, 8) : moof.number(at + 4, 4)
                        let zero = base ?? time
                        base = zero
                        moof.put(time >= zero ? time - zero : 0, at + 4, wide ? 8 : 4)
                    }
                }
                try handle.seek(toOffset: position)
                try handle.write(contentsOf: moof)
            }
            position += UInt64(box.range.count)
        }
        if base == nil { throw CocoaError(.fileReadCorruptFile) }
    }

    private static func index(_ data: Data, _ box: Box) -> [Fragment]? {
        let body = box.body
        guard body.count >= 24 else { return nil }
        let wide = data[body.lowerBound] == 1, width = wide ? 8 : 4
        var at = body.lowerBound + 8
        let scale = Double(data.number(at, 4))
        at += 4
        guard scale > 0, body.count >= 16 + 2 * width else { return nil }
        var time = data.number(at, width)
        var offset = Int64(clamping: data.number(at + width, width)) + Int64(box.range.upperBound)
        at += 2 * width + 2
        let count = Int(data.number(at, 2))
        at += 2
        guard count > 0, at + count * 12 <= body.upperBound else { return nil }
        let first = time
        var result: [Fragment] = []
        for _ in 0..<count {
            let size = data.number(at, 4), length = data.number(at + 4, 4)
            // The top bit marks an index of indexes.
            guard size < 0x8000_0000, size > 0 else { return nil }
            result.append(Fragment(bytes: offset..<offset + Int64(size), seconds: Double(time - first) / scale..<Double(time - first + length) / scale))
            offset += Int64(size)
            time += length
            at += 12
        }
        return result
    }

    /// Players add the header's length to that of the fragments, so it has to be zero.
    private static func clearLengths(_ data: inout Data, _ range: Range<Int>) -> Bool {
        for box in Box.list(in: data, range) {
            let at = box.body.lowerBound
            switch box.type {
            case "moov", "trak", "mdia", "mvex", "edts":
                guard clearLengths(&data, box.body) else { return false }
            case "mvhd", "mdhd", "tkhd":
                guard box.body.count >= 32 || box.type == "mdhd" && box.body.count >= 24 else { return false }
                let wide = data[at] == 1, gap = box.type == "tkhd" ? 8 : 4
                data.put(0, at + 4 + (wide ? 16 : 8) + gap, wide ? 8 : 4)
            case "mehd":
                data.replaceSubrange(at - 4..<at, with: Data("free".utf8))
            case "elst":
                // H.264 has one entry that skips the frame reordering delay. More would need their own arithmetic.
                guard box.body.count >= 20, data.number(at + 4, 4) == 1 else { return false }
                data.put(0, at + 8, data[at] == 1 ? 8 : 4)
            default: break
            }
        }
        return true
    }
}

private struct Box {
    var type: String, range: Range<Int>, body: Range<Int>

    init?(_ data: Data, at start: Int) {
        guard start + 8 <= data.count else { return nil }
        var size = data.number(start, 4), head = 8
        if size == 1 {
            guard start + 16 <= data.count else { return nil }
            size = data.number(start + 8, 8)
            head = 16
        }
        guard size >= UInt64(head), size < UInt64(Int64.max) - UInt64(start) else { return nil }
        type = String(decoding: data[start + 4..<start + 8], as: UTF8.self)
        range = start..<start + Int(size)
        body = start + head..<start + Int(size)
    }

    /// Consecutive boxes; the last one may reach past the data when only a part of the file is at hand.
    static func list(in data: Data, _ range: Range<Int>) -> [Box] {
        var result: [Box] = [], at = range.lowerBound
        while at < range.upperBound, let box = Box(data, at: at) {
            if box.range.upperBound > range.upperBound, range.upperBound < data.count { break }
            result.append(box)
            at = box.range.upperBound
        }
        return result
    }
}

private extension Data {
    func number(_ at: Int, _ width: Int) -> UInt64 { self[at..<at + width].reduce(0) { $0 << 8 | UInt64($1) } }
    mutating func put(_ value: UInt64, _ at: Int, _ width: Int) {
        for index in 0..<width { self[at + index] = UInt8(truncatingIfNeeded: value >> UInt64(8 * (width - 1 - index))) }
    }
}
