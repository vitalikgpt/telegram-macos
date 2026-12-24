import Foundation
public enum Api {
    public static func whole(_ w: Int, _ h: Int, _ rgba: [UInt8], _ q: Float) -> [UInt8] { let p = WebPPlanes(width: w, height: h, straightRGBA: rgba); var e = VP8Encoder(planes: p, quality: q); return (e.encode() ?? []) + (p.alpha.map { WebPAlphaCoder.encode($0, width: w, height: h) } ?? []) }
    public static func vp8(_ w: Int, _ h: Int, _ rgba: [UInt8], _ q: Float) -> [UInt8] { var e = VP8Encoder(planes: WebPPlanes(width: w, height: h, straightRGBA: rgba), quality: q); return e.encode() ?? [] }
    public static func alpha(_ w: Int, _ h: Int, _ rgba: [UInt8]) -> [UInt8] { WebPPlanes(width: w, height: h, straightRGBA: rgba).alpha.map { WebPAlphaCoder.encode($0, width: w, height: h) } ?? [] }
    public static func planes(_ w: Int, _ h: Int, _ rgba: [UInt8]) -> Int { Int(WebPPlanes(width: w, height: h, straightRGBA: rgba).luma[w]) }
}
