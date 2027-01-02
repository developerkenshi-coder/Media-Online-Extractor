// Disegna l'icona dell'app in tutte le misure: icona <cartella.iconset>. Stessa nuvola e stessa freccia di crea-exe.ps1.
import AppKit

let uscita = CommandLine.arguments[1]
try! FileManager.default.createDirectory(atPath: uscita, withIntermediateDirectories: true)

func colore(_ n: Int) -> NSColor { NSColor(srgbRed: CGFloat(n >> 16) / 255, green: CGFloat(n >> 8 & 255) / 255, blue: CGFloat(n & 255) / 255, alpha: 1) }

for (nome, lato) in [16, 32, 128, 256, 512].flatMap({ [("\($0)x\($0)", $0), ("\($0)x\($0)@2x", $0 * 2)] }) {
    let b = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: lato, pixelsHigh: lato, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: b)
    let g = NSGraphicsContext.current!.cgContext, s = CGFloat(lato) / 1024
    g.scaleBy(x: s, y: s)
    // piastrella con i margini delle icone per Mac
    let piastrella = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil)
    g.saveGState()
    g.setShadow(offset: CGSize(width: 0, height: -10 * s), blur: 20 * s, color: NSColor.black.withAlphaComponent(0.25).cgColor)
    g.addPath(piastrella)
    g.setFillColor(NSColor.white.cgColor)
    g.fillPath()
    g.restoreGState()
    g.addPath(piastrella)
    g.clip()
    g.drawLinearGradient(CGGradient(colorsSpace: nil, colors: [NSColor.white.cgColor, colore(0xDCE9E8).cgColor] as CFArray, locations: nil)!, start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 100), options: [])
    // disegno su 256, con la y verso il basso
    g.translateBy(x: 512 - 128 * 2.75, y: 512 + 147 * 2.75)
    g.scaleBy(x: 2.75, y: -2.75)
    let n = CGMutablePath()
    n.move(to: CGPoint(x: 62, y: 190))
    func arco(_ a: CGPoint, _ b: CGPoint, _ r: CGFloat) {
        let dx = b.x - a.x, dy = b.y - a.y, d = hypot(dx, dy), h = sqrt(max(0, r * r - d * d / 4))
        let c = CGPoint(x: (a.x + b.x) / 2 - dy / d * h, y: (a.y + b.y) / 2 + dx / d * h)
        n.addArc(center: c, radius: max(r, d / 2), startAngle: atan2(a.y - c.y, a.x - c.x), endAngle: atan2(b.y - c.y, b.x - c.x), clockwise: false)
    }
    let p = [(62, 190, 0), (44, 101, 46), (92, 68, 46), (200, 88, 60), (200, 190, 52)]
    for i in 1..<p.count { arco(CGPoint(x: p[i - 1].0, y: p[i - 1].1), CGPoint(x: p[i].0, y: p[i].1), CGFloat(p[i].2)) }
    n.closeSubpath()
    g.addPath(n)
    g.setFillColor(colore(0x0F766E).cgColor)
    g.fillPath()
    g.addLines(between: [(112, 112), (144, 112), (144, 172), (176, 172), (128, 226), (80, 172), (112, 172)].map { CGPoint(x: $0.0, y: $0.1) })
    g.closePath()
    g.setFillColor(colore(0xFFC04A).cgColor)
    g.fillPath()
    try! b.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(uscita)/icon_\(nome).png"))
}
