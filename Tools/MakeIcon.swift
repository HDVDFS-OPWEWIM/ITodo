import AppKit

let root = URL(fileURLWithPath: CommandLine.arguments[1])
let set = root.appendingPathComponent("IPlan.iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
let image = NSImage(size: NSSize(width: 1024, height: 1024))
image.lockFocus()
let background = NSBezierPath(roundedRect: NSRect(x: 46, y: 46, width: 932, height: 932), xRadius: 218, yRadius: 218)
NSGradient(starting: NSColor(calibratedRed: 0.24, green: 0.47, blue: 0.96, alpha: 1), ending: NSColor(calibratedRed: 0.13, green: 0.27, blue: 0.72, alpha: 1))!.draw(in: background, angle: -65)
let paper = NSBezierPath(roundedRect: NSRect(x: 233, y: 187, width: 558, height: 660), xRadius: 63, yRadius: 63)
NSColor(calibratedWhite: 1, alpha: 0.97).setFill(); paper.fill()
NSColor(calibratedRed: 0.78, green: 0.85, blue: 1, alpha: 1).setFill()
NSBezierPath(roundedRect: NSRect(x: 393, y: 810, width: 238, height: 48), xRadius: 24, yRadius: 24).fill()
for (index, y) in [650.0, 510.0, 370.0].enumerated() {
    let color = index == 2 ? NSColor(calibratedRed: 0.88, green: 0.31, blue: 0.38, alpha: 1) : NSColor(calibratedRed: 0.23, green: 0.44, blue: 0.9, alpha: 1)
    color.setStroke(); let circle = NSBezierPath(ovalIn: NSRect(x: 310, y: y - 25, width: 55, height: 55)); circle.lineWidth = 9; circle.stroke()
    if index == 0 {
        let check = NSBezierPath(); check.move(to: NSPoint(x: 319, y: y + 2)); check.line(to: NSPoint(x: 334, y: y - 10)); check.line(to: NSPoint(x: 358, y: y + 20)); check.lineWidth = 9; check.lineCapStyle = .round; check.lineJoinStyle = .round; check.stroke()
    }
    NSColor(calibratedRed: 0.29, green: 0.35, blue: 0.48, alpha: index == 0 ? 0.45 : 0.9).setFill()
    NSBezierPath(roundedRect: NSRect(x: 411, y: y - 10, width: index == 1 ? 230 : 185, height: 22), xRadius: 11, yRadius: 11).fill()
}
image.unlockFocus()
var iconChunks = Data()
func bigEndian(_ number: Int) -> Data {
    var value = UInt32(number).bigEndian
    return withUnsafeBytes(of: &value) { Data($0) }
}
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = NSSize(width: pixels, height: pixels)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels)); NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        let png = bitmap.representation(using: .png, properties: [:])!
        try png.write(to: set.appendingPathComponent(name))
        let types = [16: "icp4", 32: "icp5", 64: "icp6", 128: "ic07", 256: "ic08", 512: "ic09", 1024: "ic10"]
        if scale == 1 || pixels == 64 || pixels == 1024 {
            iconChunks.append(Data(types[pixels]!.utf8)); iconChunks.append(bigEndian(png.count + 8)); iconChunks.append(png)
        }
        if pixels == 1024 { try png.write(to: root.appendingPathComponent("icon-preview.png")) }
    }
}
var icon = Data("icns".utf8); icon.append(bigEndian(iconChunks.count + 8)); icon.append(iconChunks)
try icon.write(to: root.appendingPathComponent("IPlan.icns"))
