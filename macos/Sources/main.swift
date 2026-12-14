import AppKit
import ImageIO

// MARK: - image helpers

func nsImage(fromRGB rgb: [UInt8]) -> NSImage? {
    var rgba = [UInt8](); rgba.reserveCapacity(rgb.count / 3 * 4)
    for i in stride(from: 0, to: rgb.count, by: 3) { rgba += [rgb[i], rgb[i + 1], rgb[i + 2], 255] }
    let data = Data(rgba) as CFData
    guard let prov = CGDataProvider(data: data),
          let cg = CGImage(width: GBN.width, height: GBN.height, bitsPerComponent: 8, bitsPerPixel: 32,
                           bytesPerRow: GBN.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                           bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                           provider: prov, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    else { return nil }
    return NSImage(cgImage: cg, size: NSSize(width: GBN.width, height: GBN.height))
}

func parseHex(_ s: String) -> UInt32? { UInt32(s.trimmingCharacters(in: .whitespaces), radix: 16) }
func hex6(_ c: UInt32) -> String { String(format: "%06X", c & 0xFFFFFF) }
func nsColor(_ c: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat(c >> 16 & 255) / 255, green: CGFloat(c >> 8 & 255) / 255, blue: CGFloat(c & 255) / 255, alpha: 1)
}
func rgb24(_ c: NSColor) -> UInt32 {
    let s = c.usingColorSpace(.sRGB) ?? c
    return UInt32((s.redComponent * 255).rounded()) << 16 | UInt32((s.greenComponent * 255).rounded()) << 8 | UInt32((s.blueComponent * 255).rounded())
}

// MARK: - CLI

func runCLI(_ args: [String]) -> Int32 {
    func arg(_ f: String) -> String? { args.firstIndex(of: f).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
    do {
        if let info = arg("--info") {
            let fw = try GBN.loadFirmware(URL(fileURLWithPath: info))
            let st = try GBN.readStyle(fw)
            print("length=\(fw.count) crc=0x" + String(GBN.crc(fw), radix: 16, uppercase: true))
            print("work/sleep/shut/info/warn:", st.colors.map(hex6).joined(separator: " "))
            if let png = arg("--dump-image") {
                let rgb = try GBN.readImage(fw)
                guard let img = nsImage(fromRGB: rgb), let tiff = img.tiffRepresentation,
                      let rep = NSBitmapImageRep(data: tiff), let d = rep.representation(using: .png, properties: [:])
                else { throw GBN.Failure("PNG encode failed") }
                try d.write(to: URL(fileURLWithPath: png))
            }
            return 0
        }
        guard let bin = arg("--bin") else {
            FileHandle.standardError.write(Data("usage: gbnmaker --bin FW [--pic IMG [--scale fill|fit|stretch|crop]] [--colors work,sleep,shut,info,warn (RRGGBB)] [-o OUT.gbn]\n       gbnmaker --info FW [--dump-image out.png]\n".utf8))
            return 2
        }
        let fw = try GBN.loadFirmware(URL(fileURLWithPath: bin))
        let pic = arg("--pic")
        guard let mode = ScaleMode(rawValue: arg("--scale") ?? "fill") else { throw GBN.Failure("--scale must be one of: " + ScaleMode.allCases.map(\.rawValue).joined(separator: ", ")) }
        let rgb = try pic.map { try ImageTools.rgbBytes(from: ImageTools.load(URL(fileURLWithPath: $0)), mode: mode) }
        var style: GBN.Style?
        if let cs = arg("--colors") {
            let parts = cs.split(separator: ",").map(String.init)
            guard parts.count == 5, let vals = Optional(parts.compactMap(parseHex)), vals.count == 5 else { throw GBN.Failure("--colors needs 5 hex values") }
            style = GBN.Style(colors: vals)
        }
        let out = try GBN.build(firmware: fw, rgb: rgb, style: style)
        let dest = arg("-o") ?? GBN.outputName(bin: bin, pic: pic ?? "")
        try Data(out).write(to: URL(fileURLWithPath: dest))
        print("wrote \(dest) (\(out.count) bytes)")
        return 0
    } catch {
        FileHandle.standardError.write(Data("error: \(error)\n".utf8)); return 1
    }
}

// MARK: - GUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSTextFieldDelegate {
    var window: NSWindow!
    let imageView = NSImageView()
    let picField = NSTextField(), binField = NSTextField()
    let changeText = NSButton(checkboxWithTitle: "Change text color / 修改颜色", target: nil, action: nil)
    var hexFields = [NSTextField](), wells = [NSColorWell]()
    var currentRGB: [UInt8]?       // nil = background not modified
    var currentCG: CGImage?        // source image, re-rendered when the scale mode changes
    let scalePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    var firmwareURL: URL?
    var helpWindow: NSWindow?

    func applicationDidFinishLaunching(_ n: Notification) {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 520), styleMask: [.titled, .closable, .miniaturizable],
                         backing: .buffered, defer: false)
        w.title = "GBN_BG_MAKER"
        let v = w.contentView!
        func label(_ s: String, _ f: NSRect) { let l = NSTextField(labelWithString: s); l.frame = f; v.addSubview(l) }
        func button(_ t: String, _ f: NSRect, _ a: Selector) { let b = NSButton(title: t, target: self, action: a); b.frame = f; v.addSubview(b) }

        label("Background Image 背景图 (320×240)", NSRect(x: 20, y: 490, width: 340, height: 18))
        imageView.frame = NSRect(x: 20, y: 240, width: 400, height: 240)
        imageView.imageScaling = .scaleProportionallyUpOrDown; imageView.wantsLayer = true
        imageView.layer?.borderWidth = 1; imageView.layer?.borderColor = NSColor.gray.cgColor
        v.addSubview(imageView)

        changeText.frame = NSRect(x: 450, y: 480, width: 280, height: 22); v.addSubview(changeText)
        let names = ["Work 加热", "Sleep 休眠", "Shut 停机", "Info 信息", "Warn 提示"]
        let defaults: [UInt32] = [0x002448, 0x002448, 0x002448, 0x606060, 0xF80000]
        for (i, n) in names.enumerated() {
            let y = CGFloat(430 - i * 48)
            label(n, NSRect(x: 450, y: y, width: 90, height: 22))
            let tf = NSTextField(string: hex6(defaults[i])); tf.frame = NSRect(x: 545, y: y, width: 90, height: 24)
            tf.delegate = self; tf.tag = i; v.addSubview(tf); hexFields.append(tf)
            let cw = NSColorWell(frame: NSRect(x: 645, y: y - 2, width: 60, height: 28)); cw.color = nsColor(defaults[i])
            cw.target = self; cw.action = #selector(wellChanged(_:)); cw.tag = i; v.addSubview(cw); wells.append(cw)
        }

        label("Background Image 图片文件", NSRect(x: 20, y: 190, width: 200, height: 18))
        picField.frame = NSRect(x: 20, y: 160, width: 520, height: 24); v.addSubview(picField)
        button("…", NSRect(x: 550, y: 160, width: 50, height: 26), #selector(selectPic))
        scalePopup.frame = NSRect(x: 610, y: 160, width: 120, height: 26)
        scalePopup.addItems(withTitles: ScaleMode.allCases.map(\.rawValue)); scalePopup.target = self
        scalePopup.action = #selector(scaleChanged); scalePopup.toolTip = "How to fit images that are not 320×240"
        v.addSubview(scalePopup)
        label("Firmware 原始固件", NSRect(x: 20, y: 120, width: 200, height: 18))
        binField.frame = NSRect(x: 20, y: 90, width: 520, height: 24); v.addSubview(binField)
        button("…", NSRect(x: 550, y: 90, width: 50, height: 26), #selector(selectBin))
        button("Make New Firmware 生成固件", NSRect(x: 450, y: 30, width: 250, height: 36), #selector(make))
        button("Help 帮助", NSRect(x: 20, y: 30, width: 100, height: 30), #selector(showHelp))
        let hint = NSTextField(wrappingLabelWithString: "Pick firmware (.bin/.hex/.gbn) and optionally an image, then Make.")
        hint.frame = NSRect(x: 130, y: 30, width: 305, height: 30); hint.font = .systemFont(ofSize: 10); v.addSubview(hint)

        w.center(); w.makeKeyAndOrderFront(nil); window = w
        NSApp.activate(ignoringOtherApps: true)
        // Headless check: GBN_SNAPSHOT=out.png [GBN_PRELOAD_BIN=fw] [GBN_PRELOAD_PIC=img] [GBN_SCALE=mode]
        let env = ProcessInfo.processInfo.environment
        if let out = env["GBN_SNAPSHOT"] {
            NSApp.appearance = NSAppearance(named: .aqua)
            DispatchQueue.main.async {
                if let m = env["GBN_SCALE"] { self.scalePopup.selectItem(withTitle: m) }
                if let b = env["GBN_PRELOAD_BIN"] { self.loadBin(URL(fileURLWithPath: b)) }
                if let p = env["GBN_PRELOAD_PIC"] { self.loadPic(URL(fileURLWithPath: p)) }
                self.window.displayIfNeeded()
                let v = self.window.contentView!
                if let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                    v.cacheDisplay(in: v.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
                }
                NSApp.terminate(nil)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }

    func alert(_ t: String, _ msg: String) { let a = NSAlert(); a.messageText = t; a.informativeText = msg; a.runModal() }

    func open(_ types: [String]) -> URL? {
        let p = NSOpenPanel(); p.allowedContentTypes = types.compactMap { .init(filenameExtension: $0) }; p.allowsOtherFileTypes = true
        return p.runModal() == .OK ? p.url : nil
    }

    var scaleMode: ScaleMode { ScaleMode(rawValue: scalePopup.titleOfSelectedItem ?? "") ?? .fill }

    func renderPicture() throws {
        guard let cg = currentCG else { return }
        currentRGB = try ImageTools.rgbBytes(from: cg, mode: scaleMode)
        imageView.image = nsImage(fromRGB: currentRGB!)
    }

    @objc func selectPic() {
        guard let u = open(["png", "jpg", "jpeg", "gif", "bmp", "jfif"]) else { return }
        loadPic(u)
    }

    func loadPic(_ u: URL) {
        do {
            currentCG = try ImageTools.load(u)
            try renderPicture()
            picField.stringValue = u.path
        } catch { alert("错误 Error", "\(error)") }
    }

    @objc func scaleChanged() {
        do { try renderPicture() } catch { alert("错误 Error", "\(error)") }
    }

    @objc func selectBin() {
        guard let u = open(["gbn", "bin", "hex"]) else { return }
        loadBin(u)
    }

    func loadBin(_ u: URL) {
        do {
            let fw = try GBN.loadFirmware(u)
            let st = try GBN.readStyle(fw)
            firmwareURL = u; binField.stringValue = u.path
            for i in 0..<5 { hexFields[i].stringValue = hex6(st.colors[i]); wells[i].color = nsColor(st.colors[i]) }
            if picField.stringValue.isEmpty { currentRGB = nil; currentCG = nil; imageView.image = nsImage(fromRGB: try GBN.readImage(fw)) }
        } catch { alert("打开固件错误 Error", "\(error)") }
    }

    @objc func wellChanged(_ s: NSColorWell) { hexFields[s.tag].stringValue = hex6(rgb24(s.color)) }

    func controlTextDidChange(_ n: Notification) {
        guard let tf = n.object as? NSTextField, let c = parseHex(tf.stringValue) else { return }
        wells[tf.tag].color = nsColor(c)
    }

    @objc func make() {
        guard !binField.stringValue.isEmpty else { alert("错误", "Select firmware first / 请选择固件"); return }
        let bin = URL(fileURLWithPath: binField.stringValue)
        do {
            let fw = try GBN.loadFirmware(bin)
            var style: GBN.Style?
            if changeText.state == .on {
                var cs = [UInt32]()
                for f in hexFields {
                    guard let c = parseHex(f.stringValue) else { throw GBN.Failure("Invalid hex colour: \(f.stringValue)") }
                    cs.append(c)
                }
                style = GBN.Style(colors: cs)
            }
            let out = try GBN.build(firmware: fw, rgb: currentRGB, style: style)
            let sp = NSSavePanel(); sp.title = "保存文件"
            sp.nameFieldStringValue = GBN.outputName(bin: bin.path, pic: picField.stringValue)
            sp.allowedContentTypes = [.init(filenameExtension: "gbn")!]
            guard sp.runModal() == .OK, let dest = sp.url else { return }
            try Data(out).write(to: dest)
            alert("保存完成", "Saved \(dest.lastPathComponent)")
        } catch { alert("错误 Error", "\(error)") }
    }

    @objc func showHelp() {
        if let hw = helpWindow { hw.makeKeyAndOrderFront(nil); return }
        guard let url = Bundle.main.url(forResource: "help", withExtension: "png") ?? URL(string: "file://" + (CommandLine.arguments[0] as NSString).deletingLastPathComponent + "/help.png"),
              let img = NSImage(contentsOf: url) else { alert("Help", "help.png not found"); return }
        let s = NSSize(width: 460, height: 502)
        let hw = NSWindow(contentRect: NSRect(origin: .zero, size: s), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        hw.title = "Help 帮助"; hw.isReleasedWhenClosed = false
        let iv = NSImageView(frame: NSRect(origin: .zero, size: s)); iv.image = img; iv.imageScaling = .scaleProportionallyUpOrDown
        hw.contentView = iv; hw.center(); hw.makeKeyAndOrderFront(nil); helpWindow = hw
    }
}

if CommandLine.arguments.count > 1 { exit(runCLI(Array(CommandLine.arguments.dropFirst()))) }
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
