import SwiftUI

struct ContentView: View {
    @EnvironmentObject var proxyClient: ProxyClient
    @State private var selectedDoor: Door = .lockshop
    @State private var isUnlocking = false
    @State private var lastResult: UnlockResult?
    @State private var showResult = false
    @State private var showLog = false
    @State private var showProxyAlert = false
    
    var body: some View {
        NavigationStack {
            ZStack {
                Color(hex: "0A0E1A").ignoresSafeArea()
                GridTexture()

                VStack(spacing: 0) {

                    // Header
                    VStack(spacing: 8) {
                        Image("applogo")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 64, height: 64)
                            .padding(.bottom, 4)
                            .colorScheme(.dark)

                        Text("DOOR ACCESS")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundColor(Color(hex: "00D2FF").opacity(0.7))
                            .tracking(6)

                        Text("Aperikey")
                            .font(.system(size: 28, weight: .thin))
                            .foregroundColor(.white)
                    }
                    .padding(.top, 40)
                    .padding(.bottom, 40)

                    // Door picker
                    VStack(alignment: .leading, spacing: 10) {
                        Text("SELECT DOOR")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundColor(Color(hex: "3A7BD5").opacity(0.8))
                            .tracking(3)

                        Picker("Door", selection: $selectedDoor) {
                            Text("Lockshop").tag(Door.lockshop)
                            Text("84d West").tag(Door.west84d)
                        }
                        .pickerStyle(.segmented)
                        .padding(.top, 4)
                        .colorScheme(.dark)
                        .alert("Proxy Unreachable", isPresented: $showProxyAlert) {
                            Button("Retry") { Task { await proxyClient.verifyConnection() } }
                            Button("Dismiss", role: .cancel) { }
                        } message: {
                            Text("Could not connect to the door proxy. Check that you're on the correct network and the proxy is running.")
                        }
                        .onChange(of: proxyClient.isLinked) { linked in
                            if linked == false { showProxyAlert = true }
                        }

                        Text("door id: \(selectedDoor.rawValue)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.white.opacity(0.25))
                            .padding(.top, 2)
                    }
                    .padding(24)
                    .background(Color.white.opacity(0.04))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.08), lineWidth: 1))
                    .padding(.horizontal, 24)

                    // Unlock button
                    Button {
                        Task { await sendUnlock() }
                    } label: {
                        HStack(spacing: 12) {
                            if isUnlocking {
                                ProgressView().progressViewStyle(.circular).tint(.white).scaleEffect(0.85)
                            } else {
                                Image(systemName: "bolt.fill")
                            }
                            Text(isUnlocking ? "Sending…" : "Unlock Door")
                                .font(.system(size: 17, weight: .semibold))
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background(
                            isUnlocking
                                ? AnyView(Color.white.opacity(0.08))
                                : AnyView(LinearGradient(
                                    colors: [Color(hex: "00D2FF"), Color(hex: "3A7BD5")],
                                    startPoint: .leading, endPoint: .trailing))
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .disabled(isUnlocking)
                    .padding(.horizontal, 24)
                    .padding(.top, 16)

                    // Result banner
                    if showResult, let result = lastResult {
                        ResultBanner(result: result)
                            .padding(.horizontal, 24)
                            .padding(.top, 16)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    Spacer()

                    // Siri hint
                    VStack(spacing: 6) {
                        Image(systemName: "waveform")
                            .font(.system(size: 13))
                            .foregroundColor(.white.opacity(0.25))
                        Text("\"Hey Siri, open Lockshop\"")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(.white.opacity(0.22))
                    }
                    VStack {
                        // ... your existing content ...

                        Spacer()
                        Text("v\(Build.version)")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .padding(.bottom, 8)
                    }
                    .padding(.bottom, 36)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color(hex: "0A0E1A"), for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    // Log viewer button with live entry count badge
                    NavigationLink(destination: LogView()) {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "list.bullet.rectangle")
                                .foregroundColor(Color(hex: "00D2FF").opacity(0.7))
                            if AppLogger.shared.entries.count > 0 {
                                Text("\(min(AppLogger.shared.entries.count, 99))")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundColor(.black)
                                    .padding(3)
                                    .background(Color(hex: "00D2FF"))
                                    .clipShape(Circle())
                                    .offset(x: 6, y: -6)
                            }
                        }
                    }
                }
            }
            .preferredColorScheme(.dark)
        }
    }

    private func sendUnlock() async {
        let door = selectedDoor
        AppLogger.shared.info("UI unlock tapped — door=\(door.rawValue)")

        isUnlocking = true
        withAnimation { showResult = false }

        let result = await proxyClient.unlock(doorId: door.rawValue)

        isUnlocking = false
        lastResult = result
        withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { showResult = true }

        try? await Task.sleep(nanoseconds: 5_000_000_000)
        withAnimation { showResult = false }
    }
}

// MARK: - Result Banner

struct ResultBanner: View {
    let result: UnlockResult

    private var isSuccess: Bool { if case .success = result { return true }; return false }

    private var icon: String {
        switch result {
        case .success:            return "checkmark.circle.fill"
        case .rateLimited:        return "exclamationmark.circle.fill"
        case .serviceUnavailable: return "wifi.slash"
        case .accessDenied:       return "lock.slash.fill"
        case .networkError:       return "antenna.radiowaves.left.and.right.slash"
        }
    }

    private var message: String {
        switch result {
        case .success:                   return "Door unlocked successfully"
        case .rateLimited:               return "Too many requests — please wait"
        case .serviceUnavailable(let r): return "Service unavailable: \(r)"
        case .accessDenied(let r):       return "Access denied: \(r)"
        case .networkError(let e):       return "Network error: \(e.localizedDescription)"
        }
    }

    private var accent: Color { isSuccess ? Color(hex: "00D2FF") : Color(hex: "FF4757") }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 20)).foregroundColor(accent)
            Text(message).font(.system(size: 14, weight: .medium)).foregroundColor(.white)
            Spacer()
        }
        .padding(16)
        .background(accent.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(accent.opacity(0.3), lineWidth: 1))
    }
}

// MARK: - Background grid

struct GridTexture: View {
    var body: some View {
        GeometryReader { _ in
            Canvas { ctx, size in
                let spacing: CGFloat = 40
                for x in stride(from: CGFloat(0), through: size.width, by: spacing) {
                    var p = Path(); p.move(to: .init(x: x, y: 0)); p.addLine(to: .init(x: x, y: size.height))
                    ctx.stroke(p, with: .color(.white.opacity(0.03)), lineWidth: 1)
                }
                for y in stride(from: CGFloat(0), through: size.height, by: spacing) {
                    var p = Path(); p.move(to: .init(x: 0, y: y)); p.addLine(to: .init(x: size.width, y: y))
                    ctx.stroke(p, with: .color(.white.opacity(0.03)), lineWidth: 1)
                }
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - Hex color

extension Color {
    init(hex: String) {
        var h = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: h).scanHexInt64(&int)
        self.init(
            red:   Double((int >> 16) & 0xFF) / 255,
            green: Double((int >> 8)  & 0xFF) / 255,
            blue:  Double(int & 0xFF)          / 255
        )
    }
}
