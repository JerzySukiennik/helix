// Encyclopedia: every AirPods Pro 2 and Pro 3 feature, how to use it, and whether it works on this iPhone and this Mac.
import SwiftUI

struct Feature: Decodable, Identifiable, Hashable {
    let id: String
    let title: String
    let category: String
    let summary: String
    let how: String
    let pro2: Bool
    let pro3: Bool
    let requires: String
    let iphoneXR_iOS18: String
    let iphoneXR_note: String
    let intelMac_macOS26: String
    let intelMac_note: String
    let poland: String
    let sources: [String]

    var here: String {
        #if os(iOS)
        return iphoneXR_iOS18
        #else
        return intelMac_macOS26
        #endif
    }

    var hereNote: String {
        #if os(iOS)
        return iphoneXR_note
        #else
        return intelMac_note
        #endif
    }
}

struct Difference: Decodable, Identifiable, Hashable {
    let aspect: String
    let pro2: String
    let pro3: String
    var id: String { aspect }
}

struct Catalogue: Decodable {
    let features: [Feature]
    let differences: [Difference]

    static let shared: Catalogue = {
        guard let url = Bundle.main.url(forResource: "features", withExtension: "json"), let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(Catalogue.self, from: data) else { return Catalogue(features: [], differences: []) }
        return decoded
    }()

    static let order = ["Listening modes", "Spatial audio", "Controls", "Hearing health", "Microphone and calls", "Siri and intelligence",
                        "Fitness", "Battery and case", "Connectivity", "Fit and durability", "Find My"]
}

enum Support {
    static func symbol(_ value: String) -> String {
        switch value {
        case "yes": "checkmark"
        case "partial": "circle.lefthalf.filled"
        case "no": "xmark"
        default: "questionmark"
        }
    }

    static func word(_ value: String) -> String {
        switch value {
        case "yes": "Works"
        case "partial": "Partly"
        case "no": "Not here"
        default: "Not confirmed"
        }
    }

    static func color(_ value: String) -> Color {
        switch value {
        case "yes": Theme.ink
        case "partial": Theme.dim
        default: Theme.faint
        }
    }

    #if os(iOS)
    static let device = "This iPhone"
    #else
    static let device = "This Mac"
    #endif
}

struct EncyclopediaView: View {
    enum Filter: String, CaseIterable {
        case all, here, pro3, compare
    }

    let close: () -> Void
    @State private var filter: Filter = .all
    @State private var open: Feature?

    private var features: [Feature] {
        Catalogue.shared.features.filter { feature in
            switch filter {
            case .all, .compare: true
            case .here: feature.here == "yes" || feature.here == "partial"
            case .pro3: feature.pro3 && !feature.pro2
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                IconButton(symbol: "chevron.left") {
                    if open != nil { open = nil } else { close() }
                }
                Text(open?.category ?? "Encyclopedia").font(.ui(19, .bold)).lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .padding(.bottom, 10)

            if let feature = open {
                detail(feature)
            } else {
                list
            }
        }
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
    }

    private var list: some View {
        VStack(spacing: 10) {
            Segmented(options: [(Filter.all, "All"), (.here, "Works here"), (.pro3, "New in Pro 3"), (.compare, "2 vs 3")], selection: $filter)
                .padding(.horizontal, 12)
            ScrollView {
                LazyVStack(spacing: 8) {
                    if filter == .compare {
                        ForEach(Catalogue.shared.differences) { row in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(row.aspect).font(.ui(14.5, .semibold))
                                compareLine("Pro 2", row.pro2)
                                compareLine("Pro 3", row.pro3)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .card(16)
                        }
                    } else {
                        ForEach(Catalogue.order, id: \.self) { category in
                            let rows = features.filter { $0.category == category }
                            if !rows.isEmpty {
                                SectionLabel(text: category)
                                ForEach(rows) { feature in
                                    Button { open = feature } label: {
                                        HStack(spacing: 12) {
                                            Image(systemName: Support.symbol(feature.here))
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundStyle(Support.color(feature.here))
                                                .frame(width: 20)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(feature.title).font(.ui(14.5, .semibold)).lineLimit(1)
                                                Text(feature.summary).font(.ui(11.5)).foregroundStyle(Theme.dim).lineLimit(1)
                                            }
                                            Spacer(minLength: 6)
                                            if feature.pro3, !feature.pro2 {
                                                Text("Pro 3").font(.mono(10)).foregroundStyle(Theme.accent)
                                            }
                                        }
                                        .padding(.horizontal, 12)
                                        .frame(height: 54)
                                        .card(14)
                                    }
                                    .buttonStyle(PressStyle(scale: 0.98))
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func compareLine(_ label: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label).font(.mono(11)).foregroundStyle(label == "Pro 3" ? Theme.accent : Theme.dim).frame(width: 44, alignment: .leading)
            Text(text).font(.ui(13)).foregroundStyle(Theme.ink.opacity(0.9)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func detail(_ feature: Feature) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(feature.title).font(.ui(26, .bold)).fixedSize(horizontal: false, vertical: true)
                Text(feature.summary).font(.ui(15)).foregroundStyle(Theme.ink.opacity(0.9)).fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 8) {
                    status(Support.device, feature.here, feature.hereNote)
                    HStack(spacing: 8) {
                        chip("AirPods Pro 2", feature.pro2 ? "yes" : "no")
                        chip("AirPods Pro 3", feature.pro3 ? "yes" : "no")
                        if feature.poland != "yes" { chip("Poland", feature.poland) }
                    }
                }
                .padding(.top, 6)

                block("How to use it", feature.how)
                block("What it needs", feature.requires)

                if !feature.sources.isEmpty {
                    SectionLabel(text: "Sources")
                    ForEach(feature.sources, id: \.self) { source in
                        if let url = URL(string: source) {
                            Link(destination: url) {
                                Text(url.host ?? source)
                                    .font(.ui(12.5))
                                    .foregroundStyle(Theme.dim)
                                    .underline()
                                    .padding(.horizontal, 6)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
    }

    private func status(_ title: String, _ value: String, _ note: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: Support.symbol(value)).font(.system(size: 13, weight: .semibold)).foregroundStyle(Support.color(value)).frame(width: 20).padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(title).font(.ui(14, .semibold))
                    Spacer()
                    Text(Support.word(value)).font(.ui(12.5)).foregroundStyle(Theme.dim)
                }
                if value != "unverified", !note.isEmpty {
                    Text(note).font(.ui(12.5)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(14)
        .card(16)
    }

    private func chip(_ title: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: Support.symbol(value)).font(.system(size: 10, weight: .bold)).foregroundStyle(Support.color(value))
            Text(title).font(.ui(12, .medium)).lineLimit(1)
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .card(10)
    }

    @ViewBuilder
    private func block(_ title: String, _ text: String) -> some View {
        if text != "unverified", !text.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.ui(12.5, .semibold)).foregroundStyle(Theme.dim)
                Text(text).font(.ui(14)).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .card(16)
        }
    }
}
