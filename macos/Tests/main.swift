// Self-checking test runner (no XCTest needed: Command Line Tools only). Run: ./test.sh
import CoreGraphics
import Foundation

var failures = 0, checks = 0
func check(_ ok: Bool, _ name: String, file: String = #file, line: Int = #line) {
    checks += 1
    if !ok { failures += 1; print("FAIL \(name) (\(file.split(separator: "/").last ?? ""):\(line))") }
}
func throwsError(_ name: String, containing: String, _ body: () throws -> Void) {
    do { try body(); check(false, "\(name): expected error") }
    catch { check("\(error)".contains(containing), "\(name): error '\(error)' should contain '\(containing)'") }
}

func syntheticFirmware(extra: Int = 64) -> [UInt8] {
    var g = SystemRandomNumberGenerator()
    return (0..<(GBN.imageOffset + GBN.imageBytes + extra)).map { _ in UInt8.random(in: 0...255, using: &g) }
}

func solidImage(_ w: Int, _ h: Int, r: UInt8, g: UInt8, b: UInt8) -> CGImage {
    var px = [UInt8](); for _ in 0..<(w * h) { px += [r, g, b, 255] }
    let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    return ctx.makeImage()!
}

// MARK: RGB565
for v in 0...UInt16.max { if GBN.rgb888to565(Int32(GBN.rgb565to888(v))) != v { check(false, "565 roundtrip \(v)"); break } }
check(GBN.rgb888to565(0xF80000) == 0xF800, "red")
check(GBN.rgb888to565(0x002448) == 0x0129, "002448 -> 0x0129")   // bytes 29 01 seen in real output
check(GBN.rgb565to888(0xFFFF) == 0xF8FCF8, "white lossy")
check(GBN.rgb888to565(Int32(bitPattern: 0xFF00_2448)) == 0x0129, "high bits ignored")

// MARK: CRC (golden values from an interpreter running the original CIL)
check(GBN.crc([]) == 0xFFFF_FFFF, "crc empty")
check(GBN.crc([0x41]) == 0xF743_B0BB, "crc 'A'")
check(GBN.crc([0x00]) == 0xC704_DD7B, "crc 0x00")

// MARK: build / parse round trip
let fw = syntheticFirmware()
let img = (0..<(GBN.width * GBN.height * 3)).map { UInt8(truncatingIfNeeded: $0 &* 7) }
let style = GBN.Style(colors: [0x002448, 0x112233, 0xF80000, 0x606060, 0xF8FCF8])
do {
    let out = try GBN.build(firmware: fw, rgb: img, style: style)
    check(out.count == GBN.headerSize + fw.count, "gbn size")
    let (h, body) = try GBN.parseGBN(out)
    check(h.x1 == GBN.x1 && h.x2 == GBN.x2 && h.version == GBN.version && h.end == 0xFFFF_FFFF, "header fields")
    check(Int(h.length) == fw.count, "header length")
    check(h.crc == GBN.crc(body), "header crc")
    check(try GBN.readStyle(body).colors == [0x000048 | 0x002400, 0x102030, 0xF80000, 0x606060, 0xF8FCF8].enumerated().map { _, c in GBN.rgb565to888(GBN.rgb888to565(Int32(c))) }, "style roundtrip")
    let back = try GBN.readImage(body)
    var expected = [UInt8]()
    for i in stride(from: 0, to: img.count, by: 3) {
        let c = GBN.rgb565to888(GBN.rgb888to565(Int32(img[i]) << 16 | Int32(img[i + 1]) << 8 | Int32(img[i + 2])))
        expected += [UInt8(c >> 16 & 255), UInt8(c >> 8 & 255), UInt8(c & 255)]
    }
    check(back == expected, "image roundtrip")
    // untouched regions stay byte-identical
    check(Array(body[0..<GBN.styleOffset]) == Array(fw[0..<GBN.styleOffset]), "prefix untouched")
    check(Array(body[(GBN.imageOffset + GBN.imageBytes)...]) == Array(fw[(GBN.imageOffset + GBN.imageBytes)...]), "suffix untouched")
    // no edits => body identical to input
    check(try GBN.parseGBN(GBN.build(firmware: fw, rgb: nil, style: nil)).body == fw, "no-op build")

    // corruption detection
    var bad = out; bad[GBN.headerSize + 100] ^= 1
    throwsError("flipped body bit", containing: "CRC mismatch") { _ = try GBN.parseGBN(bad) }
    throwsError("truncated", containing: "length mismatch") { _ = try GBN.parseGBN(Array(out.dropLast(5))) }
    var magic = out; magic[0] ^= 1
    throwsError("bad magic", containing: "bad magic") { _ = try GBN.parseGBN(magic) }
    var term = out; term[20] = 0
    throwsError("bad terminator", containing: "terminator") { _ = try GBN.parseGBN(term) }
    throwsError("tiny file", containing: "Not a .gbn") { _ = try GBN.parseGBN([1, 2, 3]) }

    // loadFirmware: .gbn verified, .bin raw
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("gbn-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    try Data(out).write(to: dir.appendingPathComponent("ok.gbn"))
    try Data(bad).write(to: dir.appendingPathComponent("bad.gbn"))
    try Data(fw).write(to: dir.appendingPathComponent("raw.bin"))
    check(try GBN.loadFirmware(dir.appendingPathComponent("ok.gbn")) == body, "load .gbn")
    check(try GBN.loadFirmware(dir.appendingPathComponent("raw.bin")) == fw, "load .bin")
    throwsError("load corrupt .gbn", containing: "CRC mismatch") { _ = try GBN.loadFirmware(dir.appendingPathComponent("bad.gbn")) }
    throwsError("load missing", containing: "打开固件错误") { _ = try GBN.loadFirmware(dir.appendingPathComponent("nope.bin")) }
} catch { check(false, "build/parse threw \(error)") }

// MARK: validation
throwsError("too small", containing: "too small") { try GBN.validateFirmware([UInt8](repeating: 0, count: 1000)) }
throwsError("too large", containing: "too large") { try GBN.validateFirmware([UInt8](repeating: 0, count: GBN.maxFirmwareSize + 1)) }
throwsError("build too small", containing: "too small") { _ = try GBN.build(firmware: [0, 1], rgb: nil, style: nil) }
throwsError("bad image size", containing: "320x240") { _ = try GBN.build(firmware: fw, rgb: [0, 0, 0], style: nil) }
check((try? GBN.validateFirmware([UInt8](repeating: 0, count: GBN.imageOffset + GBN.imageBytes))) != nil, "exact minimum ok")

// MARK: output name
check(GBN.outputName(bin: "/a/FW_1.32.bin", pic: "/b/bg.png") == "FW_1.32_bg.gbn", "outputName")
check(GBN.outputName(bin: "/a/FW.bin", pic: "") == "FW_.gbn", "outputName no pic")

// MARK: image scaling
func rect(_ w: Int, _ h: Int, _ m: ScaleMode) -> CGRect { ImageTools.destRect(width: w, height: h, mode: m) }
check(rect(640, 480, .fill) == CGRect(x: 0, y: 0, width: 320, height: 240), "fill 4:3 exact")
check(rect(100, 100, .fill) == CGRect(x: 0, y: -40, width: 320, height: 320), "fill square overflows vertically")
check(rect(100, 100, .fit) == CGRect(x: 40, y: 0, width: 240, height: 240), "fit square pillarbox")
check(rect(640, 100, .fit) == CGRect(x: 0, y: 95, width: 320, height: 50), "fit wide letterbox")
check(rect(10, 10, .stretch) == CGRect(x: 0, y: 0, width: 320, height: 240), "stretch")
check(rect(400, 300, .crop) == CGRect(x: 0, y: -60, width: 400, height: 300), "crop top-left")

do {
    let big = try ImageTools.rgbBytes(from: solidImage(1000, 700, r: 10, g: 200, b: 30), mode: .fill)
    check(big.count == GBN.width * GBN.height * 3, "fill output size")
    check(stride(from: 0, to: big.count, by: 3).allSatisfy { big[$0] == 10 && big[$0 + 1] == 200 && big[$0 + 2] == 30 }, "fill solid colour everywhere")

    let fit = try ImageTools.rgbBytes(from: solidImage(100, 100, r: 255, g: 255, b: 255), mode: .fit)
    func px(_ x: Int, _ y: Int) -> [UInt8] { let o = (y * GBN.width + x) * 3; return Array(fit[o..<o + 3]) }
    check(px(0, 120) == [0, 0, 0] && px(319, 120) == [0, 0, 0], "fit: black side bars")
    check(px(160, 120) == [255, 255, 255] && px(60, 5) == [255, 255, 255], "fit: image centred")

    let small = try ImageTools.rgbBytes(from: solidImage(160, 120, r: 9, g: 9, b: 9), mode: .crop)
    check(Array(small[0..<3]) == [9, 9, 9], "crop: top-left filled")
    check(Array(small[(GBN.width * 3 * 130)..<(GBN.width * 3 * 130 + 3)]) == [0, 0, 0], "crop: remainder black")

    // exact size is pixel-identical (top row/bottom row orientation preserved)
    var px32 = [UInt8](repeating: 0, count: 320 * 240 * 4)
    for y in 0..<240 { for x in 0..<320 { let o = (y * 320 + x) * 4; px32[o] = UInt8(x % 256); px32[o + 1] = UInt8(y); px32[o + 2] = 77; px32[o + 3] = 255 } }
    let ctx = CGContext(data: &px32, width: 320, height: 240, bitsPerComponent: 8, bytesPerRow: 1280, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    for m in ScaleMode.allCases {
        let r = try ImageTools.rgbBytes(from: ctx.makeImage()!, mode: m)
        var same = true
        for y in 0..<240 { for x in 0..<320 { let o = (y * 320 + x) * 3; if r[o] != UInt8(x % 256) || r[o + 1] != UInt8(y) || r[o + 2] != 77 { same = false } } }
        check(same, "320x240 identity (\(m.rawValue))")
    }
} catch { check(false, "image tests threw \(error)") }

// MARK: optional real firmware (GBN_TEST_FW=/path/fw.bin)
if let p = ProcessInfo.processInfo.environment["GBN_TEST_FW"] {
    do {
        let real = try GBN.loadFirmware(URL(fileURLWithPath: p))
        let round = try GBN.parseGBN(GBN.build(firmware: real, rgb: nil, style: nil)).body
        check(round == real, "real firmware no-op roundtrip")
        _ = try GBN.readImage(real); _ = try GBN.readStyle(real)
        print("real firmware ok: \(p)")
    } catch { check(false, "real firmware: \(error)") }
}

print(failures == 0 ? "OK: \(checks) checks passed" : "FAILED: \(failures) of \(checks) checks")
exit(failures == 0 ? 0 : 1)
