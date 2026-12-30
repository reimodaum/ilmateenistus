import SafariServices
import SwiftUI

struct ContentView: View {
    @State private var model = ForecastViewModel()
    @State private var showsWebsite = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let notice = model.notice {
                        NoticeBanner(notice: notice, fetchedAt: model.fetchedAt) {
                            Task { await model.load() }
                        } openWebsite: {
                            showsWebsite = true
                        }
                    }
                    map
                    legends
                    footer
                }
                .padding()
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                controls
                    .padding(.horizontal)
                    .padding(.vertical, 12)
                    .background(.bar)
            }
            .navigationTitle("Ilmateenistus – precipitation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Open ilmateenistus.ee", systemImage: "safari") { showsWebsite = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if model.isLoading {
                        ProgressView()
                    } else {
                        Button("Refresh", systemImage: "arrow.clockwise") {
                            Task { await model.load() }
                        }
                    }
                }
            }
            .refreshable { await model.load() }
            .sheet(isPresented: $showsWebsite) {
                SafariView(url: IlmateenistusService.pageURL)
                    .ignoresSafeArea()
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                Task { await model.refreshIfStale() }
            } else {
                model.stopPlayback()
            }
        }
    }

    private var map: some View {
        let frameSize = model.config?.frameSize ?? CGSize(width: 700, height: 597)
        return ZStack {
            if let image = model.mapImage {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .accessibilityLabel(Text("Precipitation map of Estonia"))
            } else {
                Rectangle().fill(.quaternary)
                if model.isLoading || model.config != nil {
                    ProgressView()
                } else {
                    Image(systemName: "cloud.rain")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .aspectRatio(frameSize.width / frameSize.height, contentMode: .fit)
        .clipShape(.rect(cornerRadius: 8))
    }

    /// Legends keep their space when a layer is hidden, so the layout doesn't jump.
    private var legends: some View {
        ForEach(model.legendSlots, id: \.layer) { slot in
            VStack(alignment: .leading, spacing: 4) {
                Text(slot.layer.legendTitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                LegendImage(url: slot.imageURL)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(slot.isActive ? 1 : 0)
            .accessibilityHidden(!slot.isActive)
        }
    }

    /// Pinned to the bottom with a constant height, so the slider never moves.
    private var controls: some View {
        let config = model.config
        return VStack(spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(model.selectedDate.map(ForecastFormat.local) ?? "–")
                    .font(.title3.weight(.semibold))
                Spacer()
                Text(model.selectedDate.map(ForecastFormat.utc) ?? "")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .monospacedDigit()
            .lineLimit(1)

            HStack {
                ForEach(PrecipitationLayer.allCases) { layer in
                    Toggle(isOn: Binding(
                        get: { model.activeLayers.contains(layer) },
                        set: { _ in model.toggle(layer) }
                    )) {
                        Text(layer.label)
                    }
                    .toggleStyle(.button)
                }
                Spacer(minLength: 0)
            }
            .font(.subheadline)
            .lineLimit(1)

            VStack(spacing: 2) {
                TimeSlider(
                    hourIndex: $model.hourIndex,
                    count: config?.count ?? 1,
                    currentHour: model.currentHourIndex,
                    dayStarts: model.dayStartIndices,
                    accessibilityValue: model.selectedDate.map(ForecastFormat.local) ?? "",
                    onDragStarted: model.stopPlayback
                )

                HStack {
                    Text(config.map { ForecastFormat.local($0.startTime) } ?? " ")
                    Spacer()
                    Text(config.map { ForecastFormat.local($0.endTime) } ?? " ")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            }

            ZStack {
                HStack {
                    Button(action: model.jumpToNow) {
                        Label("Now", systemImage: "clock.arrow.circlepath")
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .font(.subheadline)
                    .disabled(model.isAtCurrentHour)
                    .accessibilityHint(Text("Moves the slider to the current hour"))
                    Spacer()
                }

                HStack(spacing: 32) {
                    Button("Previous hour", systemImage: "backward.frame.fill") { model.step(by: -1) }
                    Button(
                        model.isPlaying ? LocalizedStringKey("Pause") : LocalizedStringKey("Play"),
                        systemImage: model.isPlaying ? "pause.fill" : "play.fill"
                    ) {
                        model.togglePlayback()
                    }
                    .font(.title)
                    .frame(width: 44)
                    Button("Next hour", systemImage: "forward.frame.fill") { model.step(by: 1) }
                }
                .labelStyle(.iconOnly)
                .font(.title2)
            }
        }
        .disabled(config == nil)
    }

    private var footer: some View {
        VStack(spacing: 2) {
            if let config = model.config {
                let run = config.modelRunTime.map { String(localized: "Model run \(ForecastFormat.utc($0))") }
                let updated = model.fetchedAt.map { String(localized: "updated \(ForecastFormat.time($0))") }
                Text([run, updated].compactMap(\.self).joined(separator: " · "))
            }
            Text("Data: Keskkonnaagentuur / ilmateenistus.ee")
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
    }
}

private struct NoticeBanner: View {
    let notice: ForecastViewModel.Notice
    let fetchedAt: Date?
    let retry: () -> Void
    let openWebsite: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Button("Retry", action: retry)
                if showsWebsiteButton {
                    Button("Open website", action: openWebsite)
                }
            }
            .buttonStyle(.bordered)
            .font(.caption)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.orange.opacity(0.15), in: .rect(cornerRadius: 8))
    }

    private var title: String {
        switch notice {
        case .showingCachedForecast:
            fetchedAt.map { String(localized: "Showing forecast from \(ForecastFormat.time($0))") }
                ?? String(localized: "Showing cached forecast")
        case .failed:
            String(localized: "Forecast unavailable")
        case .renderFailed:
            String(localized: "Could not draw the map")
        }
    }

    private var message: String {
        switch notice {
        case .showingCachedForecast(let error), .failed(let error):
            error.localizedDescription
        case .renderFailed(let message):
            message
        }
    }

    private var icon: String {
        if case .showingCachedForecast = notice { "wifi.exclamationmark" } else { "exclamationmark.triangle" }
    }

    private var showsWebsiteButton: Bool {
        switch notice {
        case .showingCachedForecast(let error), .failed(let error): error.isParseFailure
        case .renderFailed: true
        }
    }
}

private struct LegendImage: View {
    let url: URL
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                Color.clear.frame(height: 30)
            }
        }
        .task(id: url) {
            image = try? await ImageLoader.shared.uiImage(from: url)
        }
    }
}

private struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

@MainActor
enum ForecastFormat {
    private static let localFormatter = formatter("EEE dd.MM HH:mm", timeZone: .tallinn)
    private static let timeFormatter = formatter("dd.MM HH:mm", timeZone: .tallinn)
    private static let utcFormatter = formatter("dd.MM HH:mm 'UTC'", timeZone: .gmt)

    static func local(_ date: Date) -> String { localFormatter.string(from: date) }
    static func time(_ date: Date) -> String { timeFormatter.string(from: date) }
    static func utc(_ date: Date) -> String { utcFormatter.string(from: date) }

    private static func formatter(_ format: String, timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter
    }
}
