import SwiftUI

/// Tracciato scritto come nei file SVG, con i soli comandi assoluti che servono qui: M L H V A Z, archi di cerchio.
func tracciato(_ s: String) -> Path {
    var p = Path(), qui = CGPoint.zero
    for m in Rx("([MLHVAZ])([^MLHVAZ]*)").tutti(s) {
        let n = m[2].split { $0 == " " || $0 == "," }.compactMap { Double($0) }
        switch m[1] {
        case "M": qui = CGPoint(x: n[0], y: n[1]); p.move(to: qui)
        case "H": qui.x = n[0]; p.addLine(to: qui)
        case "V": qui.y = n[0]; p.addLine(to: qui)
        case "L":
            for i in stride(from: 0, to: n.count, by: 2) { qui = CGPoint(x: n[i], y: n[i + 1]); p.addLine(to: qui) }
        case "A":
            let r = n[0], grande = n[3] == 1, orario = n[4] == 1, b = CGPoint(x: n[5], y: n[6])
            let dx = b.x - qui.x, dy = b.y - qui.y, d = hypot(dx, dy), h = sqrt(max(0, r * r - d * d / 4)) * (grande == orario ? -1 : 1)
            let c = CGPoint(x: (qui.x + b.x) / 2 - dy / d * h, y: (qui.y + b.y) / 2 + dx / d * h)
            p.addArc(center: c, radius: max(r, d / 2), startAngle: .radians(atan2(qui.y - c.y, qui.x - c.x)), endAngle: .radians(atan2(b.y - c.y, b.x - c.x)), clockwise: !orario)
            qui = b
        default: p.closeSubpath()
        }
    }
    return p
}

/// La nuvola che si riempie e le foto che cadono nella cartella.
struct Scena: View {
    @ObservedObject var a: Account
    @Environment(\.accessibilityReduceMotion) private var fermo

    var body: some View {
        let download = a.passo == .download, finito = download && a.percento == 100
        let cade = download && a.esito == .attivo && !a.completato && a.contati > 0
        let dondola = a.attesaAccesso != nil || (a.passo == .riepilogo && a.totale < 0)
        Disegno(livello: download ? Double(a.percento) : 0, percento: download ? a.percento : nil, finito: finito, cade: cade && !fermo, dondola: dondola && !fermo, mosso: (download && a.scaricando || dondola) && !fermo)
            .animation(fermo ? nil : .easeOut(duration: 0.7), value: a.percento)
            .id(a.numero) // cambiando account il livello salta
            .accessibilityHidden(true)
    }
}

private struct Disegno: View, Animatable {
    var livello: Double
    let percento: Int?, finito: Bool, cade: Bool, dondola: Bool, mosso: Bool
    @State private var inizio = Date.distantFuture

    var animatableData: Double { get { livello } set { livello = newValue } }

    private static let nuvola = tracciato("M62,162 A46,46 0 0 1 48,72 A44,44 0 0 1 96,42 A58,58 0 0 1 199,62 A50,50 0 0 1 206,162 Z")
    private static let retro = tracciato("M0,10 A8,8 0 0 1 8,2 L48,2 L60,14 L132,14 A8,8 0 0 1 140,22 L140,80 L0,80 Z")
    private static let fronte = tracciato("M0,38 A8,8 0 0 1 8,30 L132,30 A8,8 0 0 1 140,38 L140,92 A8,8 0 0 1 132,100 L8,100 A8,8 0 0 1 0,92 Z")

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !mosso)) { t in // ferma quando non si muove nulla: non consuma
            Canvas { g, misura in disegna(&g, misura, t.date) }
        }
        .background(LinearGradient(colors: [Tinta.scenaAlta, Tinta.scenaBassa], startPoint: .top, endPoint: .bottom))
        .onAppear { if cade { inizio = Date() } }
        .onChange(of: cade) { inizio = $0 ? Date() : .distantFuture }
    }

    private func disegna(_ g: inout GraphicsContext, _ misura: CGSize, _ ora: Date) {
        let scala = min(misura.width / 350, misura.height / 541), secondi = ora.timeIntervalSinceReferenceDate
        g.translateBy(x: (misura.width - 350 * scala) / 2, y: (misura.height - 541 * scala) / 2)
        g.scaleBy(x: scala, y: scala)

        var c = g
        c.translateBy(x: 105, y: 404)
        c.fill(Self.retro, with: .color(Color(esa: 0xE79A1C)))

        // una foto ogni 0,65 secondi, ognuna cade in 1,7
        var tocco = 1.0
        let eta = ora.timeIntervalSince(inizio)
        if eta > 0 {
            for k in max(0, Int((eta - 1.7) / 0.65))...Int(eta / 0.65) {
                let p = (eta - Double(k) * 0.65) / 1.7
                if p >= 1 { tocco = max(tocco, 1 + 0.04 * max(0, 1 - abs((p - 1) * 1.7 / 0.13 - 1))); continue }
                func caso(_ n: Int) -> Double { let x = sin(Double(k * 7 + n) * 12.9898) * 43758.5453; return (x - x.rounded(.down)) * 2 - 1 }
                var f = g
                f.translateBy(x: 155 + caso(1) * 28 * (1 - p) + 20, y: 196 + 244 * p * p + 22)
                f.rotate(by: .degrees(caso(2) * 25 * (1 - p) + caso(3) * 8 * p))
                f.translateBy(x: -20, y: -22)
                foto(f, k % 3)
            }
        }

        var n = g
        n.translateBy(x: 45, y: 78 + (dondola ? -5 * (1 - cos(secondi * .pi / 1.1)) : 0))
        n.fill(Self.nuvola, with: .color(Tinta.nuvola))
        if percento != nil {
            var o = n
            o.clip(to: Self.nuvola)
            o.translateBy(x: 0, y: 186 - 200 * livello / 100)
            for (alta, colore, giro, giu) in [(9.0, Tinta.ondaDietro, 4.6, -5.0), (-7.5, Tinta.ondaDavanti, 3.2, 0.0)] {
                var onda = Path()
                onda.move(to: CGPoint(x: 0, y: 200))
                for x in stride(from: 0.0, through: 260, by: 5) { onda.addLine(to: CGPoint(x: x, y: giu + alta * sin((x / 260 + secondi.truncatingRemainder(dividingBy: giro) / giro * (alta > 0 ? -1 : 1)) * 2 * .pi))) }
                onda.addLine(to: CGPoint(x: 260, y: 200))
                o.fill(onda, with: .color(colore))
            }
            n.draw(Text(verbatim: "\(percento!)%").font(.system(size: 50, weight: .bold)).foregroundColor(Tinta.testo), at: CGPoint(x: 130, y: 110))
        }

        var d = g
        d.translateBy(x: 105, y: 504)
        d.scaleBy(x: 1, y: tocco)
        d.translateBy(x: 0, y: -100)
        d.fill(Self.fronte, with: .color(Color(esa: 0xFFC04A)))
        if finito {
            d.fill(Path(ellipseIn: CGRect(x: 50, y: 45, width: 40, height: 40)), with: .color(Color(esa: 0x187A4B)))
            var segno = Path()
            segno.addLines([CGPoint(x: 61, y: 66), CGPoint(x: 68, y: 73), CGPoint(x: 80, y: 59)])
            d.stroke(segno, with: .color(.white), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
        }
    }

    private func foto(_ g: GraphicsContext, _ v: Int) {
        let carta = Path(roundedRect: CGRect(x: 0, y: 0, width: 40, height: 44), cornerRadius: 3)
        g.fill(carta, with: .color(.white))
        g.stroke(carta, with: .color(Color(esa: 0xC5CBD3)), lineWidth: 1)
        g.fill(Path(CGRect(x: 4, y: 4, width: 32, height: 29)), with: .color(Color(esa: [0x9AD0FF, 0xFFC9A3, 0xC9C4F5][v])))
        g.fill(Path(ellipseIn: CGRect(x: 24, y: 8, width: 8, height: 8)), with: .color(Color(esa: 0xFFF3C4)))
        g.fill(tracciato("M4,33 V26 L14,15 L23,26 L28,21 L36,29 V33 Z"), with: .color(Color(esa: [0x3E9B6E, 0xC2553F, 0x4D4A9C][v])))
    }
}

/// Logo di Ko-fi, da Simple Icons (CC0).
let logoKofi = NSImage(data: Data(##"<svg width="26" height="26" xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path fill="#FF6433" d="M 11.351 2.715 c -2.7 0 -4.986 .025 -6.83 .26 C 2.078 3.285 0 5.154 0 8.61 c 0 3.506 .182 6.13 1.585 8.493 1.584 2.701 4.233 4.182 7.662 4.182 h .83 c 4.209 0 6.494 -2.234 7.637 -4 a 9.5 9.5 0 0 0 1.091 -2.338 C 21.792 14.688 24 12.22 24 9.208 v -.415 c 0 -3.247 -2.13 -5.507 -5.792 -5.87 -1.558 -.156 -2.65 -.208 -6.857 -.208 m 0 1.947 c 4.208 0 5.09 .052 6.571 .182 2.624 .311 4.13 1.584 4.13 4 v .39 c 0 2.156 -1.792 3.844 -3.87 3.844 h -.935 l -.156 .649 c -.208 1.013 -.597 1.818 -1.039 2.546 -.909 1.428 -2.545 3.064 -5.922 3.064 h -.805 c -2.571 0 -4.831 -.883 -6.078 -3.195 -1.09 -2 -1.298 -4.155 -1.298 -7.506 0 -2.181 .857 -3.402 3.012 -3.714 1.533 -.233 3.559 -.26 6.39 -.26 m 6.547 2.287 c -.416 0 -.65 .234 -.65 .546 v 2.935 c 0 .311 .234 .545 .65 .545 1.324 0 2.051 -.754 2.051 -2 s -.727 -2.026 -2.052 -2.026 m -10.39 .182 c -1.818 0 -3.013 1.48 -3.013 3.142 0 1.533 .858 2.857 1.949 3.897 .727 .701 1.87 1.429 2.649 1.896 a 1.47 1.47 0 0 0 1.507 0 c .78 -.467 1.922 -1.195 2.623 -1.896 1.117 -1.039 1.974 -2.364 1.974 -3.897 0 -1.662 -1.247 -3.142 -3.039 -3.142 -1.065 0 -1.792 .545 -2.338 1.298 -.493 -.753 -1.246 -1.298 -2.312 -1.298"/></svg>"##.utf8))!
