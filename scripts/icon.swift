import AppKit
import Foundation

let folder = URL(fileURLWithPath:"dist/Chrona.iconset")
try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
for size in [16,32,128,256,512] {
    for scale in 1...2 {
        let n = size*scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let canvas = NSGraphicsContext(bitmapImageRep:bitmap)!
        NSGraphicsContext.current = canvas
        let cg = canvas.cgContext
        cg.scaleBy(x:CGFloat(n)/1024,y:CGFloat(n)/1024)
        let square = NSBezierPath(roundedRect:NSRect(x:88,y:88,width:848,height:848),xRadius:198,yRadius:198)
        NSGradient(colors:[NSColor(srgbRed:0.04,green:0.13,blue:0.24,alpha:1),NSColor(srgbRed:0.04,green:0.31,blue:0.40,alpha:1)])!.draw(in:square,angle:55)
        let center = CGPoint(x:512,y:512)
        for (radius, from, to, color) in [(285.0,120.0,412.0,NSColor.white),(181.0,90.0,330.0,NSColor(srgbRed:0.29,green:0.95,blue:0.81,alpha:1))] {
            let ring = NSBezierPath()
            ring.appendArc(withCenter:center,radius:radius,startAngle:from,endAngle:to)
            ring.lineWidth = 64
            ring.lineCapStyle = .round
            color.setStroke()
            ring.stroke()
        }
        let hand = NSBezierPath()
        hand.move(to:center); hand.line(to:CGPoint(x:665,y:680))
        hand.lineWidth = 58; hand.lineCapStyle = .round
        NSColor.white.setStroke(); hand.stroke()
        NSGraphicsContext.current = nil
        let file = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent(file))
    }
}
