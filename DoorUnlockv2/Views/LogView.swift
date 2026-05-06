import SwiftUI

struct LogView: View {
    @ObservedObject var logger = AppLogger.shared
    @State private var filterLevel: LogLevel? = nil
    @State private var showClearConfirm = false
    @State private var searchText = ""

    private var filtered: [LogEntry] {
        logger.entries
            .filter { entry in
                if let f = filterLevel, entry.level != f { return false }
                if !searchText.isEmpty,
                   !entry.message.localizedCaseInsensitiveContains(searchText) { return false }
                return true
            }
    }

    var body: some View {
        ZStack {
            Color(hex: "0A0E1A").ignoresSafeArea()

            VStack(spacing: 0) {

                // Filter bar
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        FilterChip(label: "ALL",   active: filterLevel == nil)   { filterLevel = nil }
                        FilterChip(label: "INFO",  active: filterLevel == .info)  { filterLevel = .info }
                        FilterChip(label: "WARN",  active: filterLevel == .warn)  { filterLevel = .warn }
                        FilterChip(label: "ERROR", active: filterLevel == .error) { filterLevel = .error }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }

                // Search bar
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.white.opacity(0.3))
                    TextField("Search log…", text: $searchText)
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundColor(.white)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    if !searchText.isEmpty {
                        Button { searchText = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.white.opacity(0.3))
                        }
                    }
                }
                .padding(10)
                .background(Color.white.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .padding(.horizontal, 16)
                .padding(.bottom, 8)

                Divider().background(Color.white.opacity(0.08))

                // Log entries
                if filtered.isEmpty {
                    Spacer()
                    Text(logger.entries.isEmpty ? "No log entries yet." : "No entries match filter.")
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundColor(.white.opacity(0.3))
                    Spacer()
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                ForEach(filtered) { entry in
                                    LogRow(entry: entry)
                                        .id(entry.id)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .onChange(of: logger.entries.count) { _, _ in
                            if let last = filtered.last {
                                withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                            }
                        }
                        // Scroll to bottom on appear
                        .onAppear {
                            if let last = filtered.last {
                                proxy.scrollTo(last.id, anchor: .bottom)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Log")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color(hex: "0A0E1A"), for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showClearConfirm = true
                } label: {
                    Image(systemName: "trash")
                        .foregroundColor(Color(hex: "FF4757").opacity(0.8))
                }
            }
            ToolbarItem(placement: .navigationBarLeading) {
                Text("\(filtered.count) entries")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.white.opacity(0.3))
            }
        }
        .confirmationDialog("Clear all log entries?", isPresented: $showClearConfirm, titleVisibility: .visible) {
            Button("Clear Log", role: .destructive) { AppLogger.shared.clearLog() }
            Button("Cancel", role: .cancel) {}
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Log Row

struct LogRow: View {
    let entry: LogEntry

    private var levelColor: Color {
        switch entry.level {
        case .info:  return Color(hex: "00D2FF")
        case .warn:  return Color(hex: "FFB300")
        case .error: return Color(hex: "FF4757")
        }
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            // Level indicator bar
            Rectangle()
                .fill(levelColor)
                .frame(width: 3)
                .padding(.vertical, 4)

            VStack(alignment: .leading, spacing: 2) {
                // Timestamp + level badge
                HStack(spacing: 6) {
                    Text(Self.timeFormatter.string(from: entry.timestamp))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.white.opacity(0.35))

                    Text(entry.level.rawValue)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundColor(levelColor)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(levelColor.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                }

                // Message
                Text(entry.message)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(.white.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.01))
    }
}

// MARK: - Filter Chip

struct FilterChip: View {
    let label: String
    let active: Bool
    let action: () -> Void

    private var chipColor: Color {
        switch label {
        case "INFO":  return Color(hex: "00D2FF")
        case "WARN":  return Color(hex: "FFB300")
        case "ERROR": return Color(hex: "FF4757")
        default:      return Color(hex: "3A7BD5")
        }
    }

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundColor(active ? .black : chipColor.opacity(0.7))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(active ? chipColor : chipColor.opacity(0.1))
                .clipShape(Capsule())
        }
    }
}


