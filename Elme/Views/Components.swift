import SwiftUI
import UIKit

/// Szerkesztőségi, visszafogott stílus: a szó a főszereplő, a UI semleges.
enum Theme {
    static func word(_ size: CGFloat = 36) -> Font { .system(size: size, weight: .semibold, design: .serif) }
    static func body(_ size: CGFloat = 19) -> Font { .system(size: size, weight: .regular, design: .serif) }
    static let label = Font.system(size: 12, weight: .semibold).smallCaps()
    static let padding: CGFloat = 24
}

struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.caption.weight(.semibold))
            .tracking(1.2)
            .foregroundStyle(.secondary)
    }
}

/// A négy értékelő gomb. A javasolt értékelés kiemelve jelenik meg.
struct RatingBar: View {
    let suggested: Rating?
    let onRate: (Rating) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Mennyire ment?")
            HStack(spacing: 8) {
                ForEach(Rating.allCases) { rating in
                    Button {
                        onRate(rating)
                    } label: {
                        Text(rating.label)
                            .font(.subheadline.weight(rating == suggested ? .semibold : .regular))
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(RatingButtonStyle(highlighted: rating == suggested, tint: tint(for: rating)))
                }
            }
        }
    }

    private func tint(for rating: Rating) -> Color {
        switch rating {
        case .again: return .red
        case .hard: return .orange
        case .good: return .green
        case .easy: return .blue
        }
    }
}

private struct RatingButtonStyle: ButtonStyle {
    let highlighted: Bool
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(highlighted ? Color.white : Color.primary)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(highlighted ? tint : Color(.secondarySystemBackground))
            )
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct PrimaryButton: View {
    let title: String
    var systemImage: String? = nil
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                if let systemImage { Image(systemName: systemImage) }
                Text(title)
            }
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 52)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: 14))
        .disabled(disabled)
    }
}

struct SecondaryButton: View {
    let title: String
    var systemImage: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                if let systemImage { Image(systemName: systemImage) }
                Text(title)
            }
            .font(.subheadline.weight(.medium))
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.roundedRectangle(radius: 12))
    }
}

/// "+8 / 10 p" jelvény a feladatok eredményéhez.
struct PointsBadge: View {
    let points: Int
    let max: Int

    var body: some View {
        Text(max > 0 ? "+\(points) / \(max) p" : "+\(points) p")
            .font(.subheadline.weight(.semibold).monospacedDigit())
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.accentColor.opacity(points > 0 ? 0.15 : 0.06)))
            .foregroundStyle(points > 0 ? Color.primary : Color.secondary)
    }
}

extension Date {
    var huShort: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "hu_HU")
        f.dateFormat = "MMM d."
        return f.string(from: self)
    }

    var huLong: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "hu_HU")
        f.dateFormat = "MMMM d., EEEE"
        return f.string(from: self)
    }

    /// "ma", "holnap", "5 nap múlva"
    var relativeDue: String {
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: self)).day ?? 0
        switch days {
        case ..<1: return "ma"
        case 1: return "holnap"
        default: return "\(days) nap múlva"
        }
    }
}

extension UIImage {
    /// A fotók kicsinyítése tárolás előtt (max. 800 px).
    func downscaledJPEG(maxSide: CGFloat = 800) -> Data? {
        let scale = min(1, maxSide / max(size.width, size.height))
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
        return image.jpegData(compressionQuality: 0.8)
    }
}
