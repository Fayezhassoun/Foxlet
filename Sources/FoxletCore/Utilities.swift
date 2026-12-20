import Foundation

public struct RGB: Equatable {
    public let r: Int
    public let g: Int
    public let b: Int
    public init?(hex: String) {
        var s = hex.trimmed
        if s.first == "#" { s.removeFirst() }
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        guard s.count == 6, s.allSatisfy(\.isHexDigit), let value = Int(s, radix: 16) else { return nil }
        r = (value >> 16) & 255; g = (value >> 8) & 255; b = value & 255
    }
    public var hex: String { String(format: "#%02X%02X%02X", r, g, b) }
    public var css: String { "rgb(\(r), \(g), \(b))" }
    public var hsl: String {
        let v = [r,g,b].map { Double($0)/255 }
        let hi = v.max()!, lo = v.min()!, delta = hi - lo, l = (hi + lo) / 2
        let saturation = delta == 0 ? 0 : delta / (1 - abs(2*l-1))
        var hue: Double = 0
        if delta > 0 {
            if hi == v[0] { hue = (v[1]-v[2])/delta }
            else if hi == v[1] { hue = (v[2]-v[0])/delta + 2 }
            else { hue = (v[0]-v[1])/delta + 4 }
            if hue < 0 { hue += 6 }
        }
        return "hsl(\(Int((hue*60).rounded())%360), \(Int((saturation*100).rounded()))%, \(Int((l*100).rounded()))%)"
    }
    private var luminance: Double {
        func linear(_ x: Int) -> Double {
            let v = Double(x)/255
            return v <= 0.04045 ? v/12.92 : pow((v+0.055)/1.055, 2.4)
        }
        return linear(r)*0.2126 + linear(g)*0.7152 + linear(b)*0.0722
    }
    public func contrast(_ other: RGB) -> Double {
        (max(luminance,other.luminance) + 0.05)/(min(luminance,other.luminance) + 0.05)
    }
}

public enum Transform: String, Sendable, CaseIterable {
    case pretty = "Format JSON", compact = "Minify JSON", upper = "UPPERCASE", lower = "lowercase"
    case title = "Title Case", trim = "Trim lines", unique = "Unique lines", sort = "Sort lines"
    case slug = "Slug", url = "URL encode", unurl = "URL decode", base64 = "Base64 encode"
    case decode = "Base64 decode", timestamp = "Unix to date", date = "Date to Unix"
    public func apply(_ value: String) throws -> String {
        let text = value.trimmed
        switch self {
        case .pretty, .compact:
            let json = try JSONSerialization.jsonObject(with: Data(value.utf8), options: [.fragmentsAllowed])
            let options: JSONSerialization.WritingOptions = self == .pretty ?
                [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed] :
                [.sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed]
            return String(decoding: try JSONSerialization.data(withJSONObject: json, options: options), as: UTF8.self)
        case .upper: return value.uppercased()
        case .lower: return value.lowercased()
        case .title: return value.capitalized
        case .trim: return value.components(separatedBy: .newlines).map(\.trimmed).joined(separator: "\n").trimmed
        case .unique:
            var used = Set<String>()
            return value.components(separatedBy: "\n").filter { used.insert($0).inserted }.joined(separator: "\n")
        case .sort: return value.components(separatedBy: "\n").sorted { $0.localizedStandardCompare($1) == .orderedAscending }.joined(separator: "\n")
        case .slug:
            return text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
                .lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: "-")
        case .url: return value.addingPercentEncoding(withAllowedCharacters: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? value
        case .unurl:
            guard let result = value.removingPercentEncoding else { throw ToolError("Invalid percent escape.") }
            return result
        case .base64: return Data(value.utf8).base64EncodedString()
        case .decode:
            guard let data = Data(base64Encoded: text.components(separatedBy: .whitespacesAndNewlines).joined()),
                  let string = String(data: data, encoding: .utf8) else { throw ToolError("Enter Base64-encoded UTF-8 text.") }
            return string
        case .timestamp:
            guard var n = Double(text), n.isFinite, abs(n) < 1e15 else { throw ToolError("Enter Unix seconds or milliseconds.") }
            if abs(n) > 1e11 { n /= 1000 }
            return ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: n))
        case .date:
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions.insert(.withFractionalSeconds)
            guard let d = ISO8601DateFormatter().date(from: text) ?? formatter.date(from: text) else {
                throw ToolError("Use an ISO date such as 2026-01-01T12:00:00Z.")
            }
            return String(Int(d.timeIntervalSince1970))
        }
    }
}

public struct ToolError: LocalizedError {
    public var errorDescription: String?
    public init(_ message: String) { errorDescription = message }
}

public enum Generator: String, Sendable, CaseIterable {
    case uuid = "UUID", unix = "Unix time", date = "ISO date", password = "Password", filler = "Sample text", color = "Color"
    public func generate(length: Int = 24) -> String {
        switch self {
        case .uuid: return UUID().uuidString.lowercased()
        case .unix: return String(Int(Date().timeIntervalSince1970))
        case .date: return ISO8601DateFormatter().string(from: Date())
        case .password:
            let sets = ["ABCDEFGHJKLMNPQRSTUVWXYZ", "abcdefghijkmnopqrstuvwxyz", "23456789", "!@#$%&*-_+=?"]
            let all = Array(sets.joined())
            var random = SystemRandomNumberGenerator()
            var result = sets.map { $0.randomElement(using: &random)! }
            while result.count < min(128,max(8,length)) { result.append(all.randomElement(using: &random)!) }
            return String(result.shuffled(using: &random))
        case .filler:
            return ["The last light of the day slips behind the ridge. A fox pauses on the path, listening for a sound beneath the leaves.",
                    "Mist pools between the pines at dawn. Above the valley, a narrow trail winds past an old stone wall and into the sun.",
                    "We reached the clearing by late afternoon. Beyond the trees, the river flashed silver in the half-light."].randomElement()!
        case .color: return String(format: "#%06X", Int.random(in: 0...0xFFFFFF))
        }
    }
}

public enum Chords {
    static let sharps = ["C","C#","D","D#","E","F","F#","G","G#","A","A#","B"]
    static let flats = ["C","Db","D","Eb","E","F","Gb","G","Ab","A","Bb","B"]
    public static func transpose(_ string: String, by amount: Int, useFlats: Bool = false) -> String {
        let note = #"[A-G][#b]?"#
        let chord = #"(?<![\p{L}\d#])("# + note + #")((?:(?:maj|min|dim|aug|add|sus|m|M|[°ø+\-])?[0-9]*(?:sus[24])?(?:add\d+)?(?:[#b]\d+)*)?)(?:/("# + note + #"))?(?![\p{L}\d#])"#
        let regex = try! NSRegularExpression(pattern: chord)
        let names = useFlats ? flats : sharps
        func shift(_ note: String) -> String {
            guard let i = sharps.firstIndex(of: note) ?? flats.firstIndex(of: note) else { return note }
            return names[(i + amount%12 + 12)%12]
        }
        return string.components(separatedBy: "\n").map { line in
            let ns = line as NSString
            let matches = regex.matches(in: line, range: NSRange(location: 0, length: ns.length))
            let remainder = regex.stringByReplacingMatches(in: line, range: NSRange(location: 0, length: ns.length), withTemplate: "")
            let lyric = remainder.contains(where: \.isLetter)
            let result = NSMutableString(string: line)
            for match in matches.reversed() {
                let r = match.range
                if lyric && !(r.location > 0 && NSMaxRange(r) < ns.length
                              && ns.substring(with: NSRange(location:r.location-1,length:1)) == "["
                              && ns.substring(with: NSRange(location:NSMaxRange(r),length:1)) == "]") { continue }
                var replacement = shift(ns.substring(with: match.range(at: 1))) + ns.substring(with: match.range(at: 2))
                if match.range(at: 3).location != NSNotFound { replacement += "/" + shift(ns.substring(with: match.range(at: 3))) }
                result.replaceCharacters(in: r, with: replacement)
            }
            return String(result)
        }.joined(separator: "\n")
    }
}

public struct Pitch: Sendable {
    public let frequency: Double
    public var midi: Double { 69 + 12*log2(frequency/440) }
    public var cents: Int { Int(((midi - midi.rounded()) * 100).rounded()) }
    public var note: String {
        let n = Int(midi.rounded())
        return Chords.sharps[(n%12+12)%12] + String(n/12-1)
    }
    public static func detect(samples: [Float], rate: Double) -> Pitch? {
        guard rate.isFinite, rate > 4000, rate <= 384000, samples.count > 512 else { return nil }
        let step = max(1, Int(rate / 12000))
        let signal = stride(from: 0, to: samples.count-step+1, by: step).map { i in
            Double(samples[i..<i+step].reduce(0,+))/Double(step)
        }
        let sr = rate/Double(step), length = signal.count/2
        let minLag = max(2, Int(sr / 1500)), maxLag = min(length-1,Int(sr/45))
        guard maxLag > minLag+1 else { return nil }
        let energy = signal.reduce(0) { $0 + $1*$1 } / Double(signal.count)
        guard energy > 0.00001 else { return nil }
        var diffs = [Double](repeating: 1, count: maxLag + 1)
        var acc = 0.0
        for lag in 1...maxLag {
            var diff = 0.0
            for i in 0..<length { let d = signal[i]-signal[i+lag]; diff += d*d }
            acc += diff
            diffs[lag] = acc > 0 ? (diff * Double(lag) / acc) : 1
        }
        guard var lag = (minLag..<maxLag).first(where: { diffs[$0] < 0.14 }) else { return nil }
        while lag < maxLag && diffs[lag+1] < diffs[lag] { lag += 1 }
        let a = diffs[lag-1], b = diffs[lag], c = diffs[min(lag+1,maxLag)]
        let shift = abs(a-2*b+c)>1e-10 ? min(0.5,max(-0.5,0.5*(a-c)/(a-2*b+c))) : 0
        return Pitch(frequency: sr/(Double(lag)+shift))
    }
}
