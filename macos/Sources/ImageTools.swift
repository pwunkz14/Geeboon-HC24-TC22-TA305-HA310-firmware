// ImageTools: convert any image to the 320x240 RGB canvas the firmware expects.
import CoreGraphics
import Foundation
import ImageIO

enum ScaleMode: String, CaseIterable {
    case fill     // scale to cover 320x240, centre-crop the overflow (default)
    case fit      // scale to fit inside 320x240, black bars
    case stretch  // ignore aspect ratio
    case crop     // no scaling, top-left aligned (behaviour of the original tool)
}

enum ImageTools {
    /// Destination rect in CoreGraphics coordinates (origin bottom-left) for a w x h source.
    static func destRect(width w: Int, height h: Int, mode: ScaleMode) -> CGRect {
        let W = CGFloat(GBN.width), H = CGFloat(GBN.height), iw = CGFloat(w), ih = CGFloat(h)
        switch mode {
        case .stretch: return CGRect(x: 0, y: 0, width: W, height: H)
        case .crop: return CGRect(x: 0, y: H - ih, width: iw, height: ih)
        case .fill, .fit:
            let s = mode == .fill ? max(W / iw, H / ih) : min(W / iw, H / ih)
            return CGRect(x: (W - iw * s) / 2, y: (H - ih * s) / 2, width: iw * s, height: ih * s)
        }
    }

    /// Packed RGB, 320x240, row-major. Transparency is composited over black.
    static func rgbBytes(from cg: CGImage, mode: ScaleMode = .fill) throws -> [UInt8] {
        guard cg.width > 0, cg.height > 0 else { throw GBN.Failure("Image is empty") }
        let W = GBN.width, H = GBN.height
        var px = [UInt8](repeating: 0, count: W * H * 4)
        let ok = px.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
            ctx.interpolationQuality = (cg.width == W && cg.height == H) || mode == .crop ? .none : .high
            ctx.draw(cg, in: destRect(width: cg.width, height: cg.height, mode: mode))
            return true
        }
        guard ok else { throw GBN.Failure("Cannot read image") }
        var out = [UInt8](); out.reserveCapacity(W * H * 3)
        for i in 0..<(W * H) { out += [px[4 * i], px[4 * i + 1], px[4 * i + 2]] }
        return out
    }

    static func load(_ url: URL) throws -> CGImage {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil)
        else { throw GBN.Failure("Cannot open image \(url.path)") }
        return img
    }
}
