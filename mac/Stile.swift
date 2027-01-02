import SwiftUI

extension NSColor {
    convenience init(esa n: Int) { self.init(srgbRed: CGFloat(n >> 16) / 255, green: CGFloat(n >> 8 & 255) / 255, blue: CGFloat(n & 255) / 255, alpha: 1) }
}
extension Color {
    init(esa n: Int) { self.init(nsColor: NSColor(esa: n)) }
}

/// Gli stessi colori del programma per Windows, chiari e scuri.
enum Tinta {
    private static func t(_ chiaro: Int, _ scuro: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(esa: scuro) : NSColor(esa: chiaro) })
    }
    static let carta = t(0xFFFFFF, 0x1B2027), campo = t(0xFFFFFF, 0x232A32), campoSpento = t(0xF4F5F7, 0x1F252C), testo = t(0x1F2933, 0xE8ECEF), tenue = t(0x5B6672, 0xA9B4BE)
    static let riga = t(0xC5CBD3, 0x4A5662), accento = t(0x0F766E, 0x0F7F76), accentoSopra = t(0x0C625C, 0x12928A), accentoPremuto = t(0x0A4F4A, 0x0C6A63), accentoSpento = t(0x94A3A8, 0x3D5956)
    static let link = t(0x0F766E, 0x63C9BF), sopra = t(0xF1F3F5, 0x27303A), premuto = t(0xE2E6EA, 0x333F4A), scelto = t(0xE4EFEE, 0x223837), sceltoRiga = t(0xA3C9C5, 0x35706A), traccia = t(0xDDE2E7, 0x37424D)
    static let scenaAlta = t(0xD5DBE1, 0x2B343D), scenaBassa = t(0xF3F5F7, 0x1F262D), nuvola = t(0xFFFFFF, 0x46535F), ondaDietro = t(0xB9DDD9, 0x2B6F69), ondaDavanti = t(0x7FC1BA, 0x1F857C)
    static let errore = t(0xB3261E, 0xFF9188), attenzione = t(0xC25A00, 0xFFA050)
}

private let angolo = RoundedRectangle(cornerRadius: 7)

/// Rende la larghezza piena e reagisce a mouse, pressione e pulsante spento.
struct Pieno: ButtonStyle {
    var primario = true
    private struct Corpo: View {
        let c: Configuration, primario: Bool
        @Environment(\.isEnabled) private var acceso
        @State private var sopra = false
        var body: some View {
            c.label
                .font(.system(size: primario ? 15 : 14, weight: primario ? .semibold : .regular))
                .foregroundColor(primario ? .white : Tinta.testo)
                .lineLimit(1)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(angolo.fill(primario ? !acceso ? Tinta.accentoSpento : c.isPressed ? Tinta.accentoPremuto : sopra ? Tinta.accentoSopra : Tinta.accento
                                                 : c.isPressed ? Tinta.premuto : sopra && acceso ? Tinta.sopra : Tinta.campo))
                .overlay { if !primario { angolo.strokeBorder(Tinta.riga) } }
                .opacity(primario || acceso ? 1 : 0.55)
                .contentShape(angolo)
                .onHover { sopra = $0 }
        }
    }
    func makeBody(configuration: Configuration) -> some View { Corpo(c: configuration, primario: primario) }
}

struct Collegamento: ButtonStyle {
    private struct Corpo: View {
        let c: Configuration
        @Environment(\.isEnabled) private var acceso
        @State private var sopra = false
        var body: some View {
            c.label.overlay(alignment: .bottom) { if sopra && acceso { Rectangle().frame(height: 1) } }.foregroundColor(Tinta.link).opacity(c.isPressed || !acceso ? 0.6 : 1).padding(.vertical, 5).contentShape(Rectangle())
                .onHover { sopra = $0; if $0 { NSCursor.pointingHand.push() } else { NSCursor.pop() } }
        }
    }
    func makeBody(configuration: Configuration) -> some View { Corpo(c: configuration) }
}

extension ButtonStyle where Self == Pieno {
    static var primario: Pieno { Pieno() }
    static var secondario: Pieno { Pieno(primario: false) }
}
extension ButtonStyle where Self == Collegamento { static var collegamento: Collegamento { Collegamento() } }

extension View {
    /// Cornice dei campi di testo.
    func campo(alto: CGFloat = 44, attivo: Bool) -> some View { modifier(Campo(alto: alto, attivo: attivo)) }
    func titolo(_ misura: CGFloat = 25) -> some View { font(.system(size: misura, weight: .semibold)).foregroundColor(Tinta.testo).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader) }
    func corpo(_ misura: CGFloat = 14) -> some View { font(.system(size: misura)).lineSpacing(3).foregroundColor(Tinta.tenue).fixedSize(horizontal: false, vertical: true) }
    func etichetta() -> some View { font(.system(size: 14, weight: .semibold)).foregroundColor(Tinta.testo) }
    func errore() -> some View { font(.system(size: 14)).lineSpacing(3).foregroundColor(Tinta.errore).fixedSize(horizontal: false, vertical: true) }
}

private struct Campo: ViewModifier {
    let alto: CGFloat, attivo: Bool
    @Environment(\.isEnabled) private var acceso
    func body(content: Content) -> some View {
        content.textFieldStyle(.plain).foregroundColor(Tinta.testo).padding(.horizontal, 11).frame(height: alto)
            .background(angolo.fill(acceso ? Tinta.campo : Tinta.campoSpento))
            .overlay(angolo.strokeBorder(attivo ? Tinta.accento : Tinta.riga, lineWidth: attivo ? 2 : 1))
    }
}

struct Barra: View {
    let percento: Int, alta: CGFloat
    var body: some View {
        GeometryReader { g in
            Capsule().fill(Tinta.traccia)
            Capsule().fill(Tinta.accento).frame(width: g.size.width * CGFloat(percento) / 100)
        }
        .frame(height: alta)
        .accessibilityElement()
        .accessibilityLabel(T("Avanzamento"))
        .accessibilityValue("\(percento)%")
    }
}
