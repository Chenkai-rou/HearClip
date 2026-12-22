// swift AppIcon.swift <ico> <png>. Original mark, shared across platform build assets.
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
func tile(_ size: Int, rounded: Bool) -> (CGImage, [UInt8]) {
    var pixels = [UInt8](repeating: 0, count: size*size*4)
    let color = CGColorSpaceCreateDeviceRGB()
    let image = pixels.withUnsafeMutableBytes { storage -> CGImage in
        let c = CGContext(data:storage.baseAddress, width:size,height:size,bitsPerComponent:8,
                          bytesPerRow:size*4, space:color, bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.scaleBy(x: CGFloat(size)/100, y: CGFloat(size)/100)
        if rounded {
            c.addPath(CGPath(roundedRect:CGRect(x:1,y:1,width:98,height:98),cornerWidth:23,cornerHeight:23,transform:nil))
            c.clip()
        }
        let gradient = CGGradient(colorSpace:color, colorComponents:[
            0.025,0.561,0.484,1, 0.0,0.38,0.38,1
        ], locations:[0,1], count:2)!
        c.drawLinearGradient(gradient, start:CGPoint(x:0,y:100), end:CGPoint(x:100,y:0), options:[])
        c.setStrokeColor(CGColor(gray:1,alpha:1)); c.setLineCap(.round)
        c.setLineWidth(size < 32 ? 7.2 : 6.4)
        for (i,half) in [4.5,16,28,19.0,7.0].enumerated() {
            let x = CGFloat(20 + 15*i)
            c.move(to:CGPoint(x:x,y:50-half))
            c.addLine(to:CGPoint(x:x,y:50+half))
            c.strokePath()
        }
        return c.makeImage()!
    }
    return (image,pixels)
}
extension Data {
    mutating func le<T:FixedWidthInteger>(_ value:T) {
        var little = value.littleEndian
        Swift.withUnsafeBytes(of:&little) { append(contentsOf:$0) }
    }
}
let sizes = [16,24,32,48,64,128,256]
var head = Data()
var body = Data()
head.le(UInt16(0)); head.le(UInt16(1)); head.le(UInt16(sizes.count))
for size in sizes {
    let pixels = tile(size,rounded:true).1
    var icon = Data()
    let stride = ((size + 31)/32)*4
    for n in [40,size,size*2] { icon.le(UInt32(n)) }
    icon.le(UInt16(1)); icon.le(UInt16(32))
    for n in [0,size*size*4,0,0,0,0] { icon.le(UInt32(n)) }
    var mask = Data(count:stride*size)
    for y in 0..<size {
        for x in 0..<size {
            let index = ((size-1-y)*size+x)*4
            let alpha = Int(pixels[index+3])
            if alpha == 0 { mask[y*stride+x/8] |= 1 << (7-x%8) }
            for channel in [2,1,0] {
                icon.append(UInt8(clamping: Int(pixels[index+channel])*255/max(alpha,1)))
            }
            icon.append(UInt8(alpha))
        }
    }
    icon.append(mask)
    head.append(UInt8(size%256)); head.append(UInt8(size%256)); head.le(UInt16(0))
    head.le(UInt16(1)); head.le(UInt16(32))
    head.le(UInt32(icon.count)); head.le(UInt32(6+sizes.count*16+body.count))
    body.append(icon)
}
head.append(body)
try head.write(to:URL(fileURLWithPath:CommandLine.arguments[1]))
let output = URL(fileURLWithPath:CommandLine.arguments[2])
let dst = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString,1,nil)!
let original = tile(1024,rounded:false).0
let rgb = CGContext(data:nil,width:1024,height:1024,bitsPerComponent:8,bytesPerRow:4096,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
rgb.draw(original,in:CGRect(x:0,y:0,width:1024,height:1024))
CGImageDestinationAddImage(dst,rgb.makeImage()!,nil)
precondition(CGImageDestinationFinalize(dst))
