import AppKit
let output = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let input = URL(fileURLWithPath: CommandLine.arguments[2])
guard let artwork = NSImage(contentsOf: input) else { fatalError("Cannot read icon image") }
let base=NSImage(size:NSSize(width:1024,height:1024),flipped:false){_ in
    let box=NSRect(x:64,y:64,width:896,height:896)
    let shape=NSBezierPath(roundedRect:box,xRadius:180,yRadius:180)
    NSGraphicsContext.saveGraphicsState()
    let shadow=NSShadow();shadow.shadowColor=NSColor.black.withAlphaComponent(0.12);shadow.shadowBlurRadius=18;shadow.shadowOffset=NSSize(width:0,height:-5);shadow.set()
    NSColor.white.setFill();shape.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.saveGraphicsState();shape.addClip()
    artwork.draw(in:box,from:.zero,operation:.sourceOver,fraction:1)
    NSGraphicsContext.restoreGraphicsState()
    return true
}
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let pixels=size*scale
        let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:pixels,pixelsHigh:pixels,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState();NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:bitmap)
        base.draw(in:NSRect(x:0,y:0,width:pixels,height:pixels))
        NSGraphicsContext.restoreGraphicsState()
        let name="icon_\(size)x\(size)"+(scale==2 ? "@2x" : "")+".png"
        try bitmap.representation(using:.png,properties:[:])!.write(to:output.appendingPathComponent(name))
    }
}
