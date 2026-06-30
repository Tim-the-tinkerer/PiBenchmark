import SwiftUI
import PiBenchmark

struct ContentView: View {
    @State private var viewModel = BenchmarkViewModel()

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.06, green: 0.08, blue: 0.14),
                    Color(red: 0.10, green: 0.12, blue: 0.20),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                header
                Divider().opacity(0.2)
                ScrollView {
                    VStack(spacing: 20) {
                        configurationCard
                        if viewModel.isRunning || viewModel.progress > 0 {
                            progressCard
                        }
                        if let result = viewModel.result {
                            resultsCard(result)
                        }
                        if let error = viewModel.errorMessage {
                            errorCard(error)
                        }
                        previewCard
                    }
                    .padding(24)
                }
            }
        }
        .frame(minWidth: 640, minHeight: 640)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    viewModel.saveResult()
                } label: {
                    Label("Save", systemImage: "square.and.arrow.down")
                }
                .help("Save results to Documents/Pi Benchmark")
                .disabled(!viewModel.canSaveResult)
            }

            ToolbarItem(placement: .automatic) {
                Button("Save As…") {
                    viewModel.saveResultAs()
                }
                .disabled(!viewModel.canSaveResult)
            }
        }
        .onChange(of: viewModel.selectedDevice) { _, _ in
            viewModel.clampDigits()
        }
        .onReceive(NotificationCenter.default.publisher(for: .saveBenchmarkResults)) { _ in
            viewModel.saveResult()
        }
        .onReceive(NotificationCenter.default.publisher(for: .saveBenchmarkResultsAs)) { _ in
            viewModel.saveResultAs()
        }
        .onReceive(NotificationCenter.default.publisher(for: .openPiBenchmarkHelp)) { _ in
            HelpWindowController.show()
        }
    }

    private var header: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [.cyan.opacity(0.8), .blue.opacity(0.6)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 48, height: 48)
                Text("π")
                    .font(.system(size: 26, weight: .bold, design: .serif))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Pi Benchmark")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                Text("Compute π on CPU, GPU, or Neural Engine")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                Label("\(viewModel.cpuCores) CPU cores", systemImage: "cpu")
                Label(viewModel.gpuName, systemImage: "gpu")
                    .lineLimit(1)
                if viewModel.npuAvailable {
                    Label(viewModel.npuBackendSummary, systemImage: "brain")
                        .lineLimit(1)
                    Label(viewModel.npuComputePlanSummary, systemImage: "point.3.connected.trianglepath.dotted")
                        .lineLimit(2)
                        .help("Compile-time plan from Core ML — actual runtime device may differ slightly.")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
    }

    private var configurationCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Compute Device", selection: $viewModel.selectedDevice) {
                    ForEach(ComputeDevice.allCases) { device in
                        Text(device.rawValue).tag(device)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(viewModel.isRunning)

                if viewModel.selectedDevice == .npu, viewModel.npuAvailable {
                    npuComputePlanCard
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(viewModel.workloadLabel)
                            .font(.headline)
                        Spacer()
                        Text(formattedDigits(viewModel.digitCount))
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(.cyan)
                    }

                    Slider(
                        value: Binding(
                            get: { Double(log10(Double(viewModel.digitCount))) },
                            set: { viewModel.digitCount = Int(pow(10, $0)) }
                        ),
                        in: log10(1)...log10(Double(viewModel.maxDigits))
                    )
                    .disabled(viewModel.isRunning)

                    HStack(spacing: 8) {
                        ForEach(viewModel.digitPresets, id: \.self) { preset in
                            Button(formattedDigits(preset)) {
                                viewModel.digitCount = preset
                            }
                            .buttonStyle(.bordered)
                            .disabled(viewModel.isRunning)
                        }
                    }
                }

                HStack {
                    if viewModel.isRunning {
                        Button("Cancel", role: .destructive) {
                            viewModel.cancelBenchmark()
                        }
                        .buttonStyle(.bordered)
                        .keyboardShortcut(.cancelAction)
                    } else {
                        Button {
                            viewModel.startBenchmark()
                        } label: {
                            Label("Run Benchmark", systemImage: "play.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .keyboardShortcut(.defaultAction)
                        .disabled(!viewModel.isDeviceAvailable(viewModel.selectedDevice))
                    }
                }

                Divider().opacity(0.25)

                saveSettingsSection
            }
            .padding(4)
        } label: {
            Label("Configuration", systemImage: "slider.horizontal.3")
                .font(.headline)
        }
    }

    private var progressCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    ProgressView()
                    Text(viewModel.statusMessage)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(viewModel.progress * 100))%")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                ProgressView(value: viewModel.progress)
                    .progressViewStyle(.linear)
            }
            .padding(4)
        } label: {
            Label("Progress", systemImage: "hourglass")
                .font(.headline)
        }
    }

    private func resultsCard(_ result: BenchmarkResult) -> some View {
        GroupBox {
            VStack(spacing: 12) {
                HStack(spacing: 16) {
                    metricTile(
                        title: "Time",
                        value: String(format: "%.3f s", result.elapsedSeconds),
                        icon: "clock"
                    )
                    metricTile(
                        title: "Throughput",
                        value: formatRate(result.digitsPerSecond),
                        icon: "speedometer"
                    )
                    metricTile(
                        title: "Digits",
                        value: formattedDigits(result.digitCount),
                        icon: "number"
                    )
                }

                HStack {
                    Image(systemName: deviceIcon(for: result.device))
                    Text(result.device.rawValue)
                    Text("·")
                        .foregroundStyle(.secondary)
                    Text(result.digitUnit)
                        .foregroundStyle(.secondary)
                }
                .font(.caption)

                saveResultsSection
            }
            .padding(4)
        } label: {
            Label("Results", systemImage: "chart.bar.fill")
                .font(.headline)
        }
    }

    private var saveSettingsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Save Settings", systemImage: "doc.badge.gearshape")
                .font(.subheadline.weight(.semibold))

            Picker("Save Format", selection: $viewModel.saveFormat) {
                ForEach(BenchmarkSaveFormat.allCases) { format in
                    Text(format.label).tag(format)
                }
            }
            .pickerStyle(.segmented)

            VStack(alignment: .leading, spacing: 4) {
                Text("Default save location")
                    .font(.caption.weight(.medium))
                Text(viewModel.defaultSaveDirectoryPath)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            Text(
                viewModel.saveFormat == .plainText
                    ? "Save writes a .txt report directly to the folder above."
                    : "Save writes a styled .rtf report directly to the folder above."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private var saveResultsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Button {
                    viewModel.saveResult()
                } label: {
                    Label("Save to Documents", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!viewModel.canSaveResult)

                Button("Save As…") {
                    viewModel.saveResultAs()
                }
                .buttonStyle(.bordered)
                .disabled(!viewModel.canSaveResult)
            }

            if viewModel.canSaveResult {
                Text("Use the toolbar Save button, ⌘S, or the buttons above after a benchmark finishes.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let saveStatusMessage = viewModel.saveStatusMessage {
                HStack(alignment: .top, spacing: 12) {
                    Text(saveStatusMessage)
                        .font(.caption)
                        .foregroundStyle(.green)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if viewModel.lastSavedPath != nil {
                        Button("Reveal in Finder") {
                            viewModel.revealLastSavedFile()
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                    }
                }
            }
        }
    }

    private func metricTile(title: String, value: String, icon: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(.cyan)
            Text(value)
                .font(.system(.title3, design: .monospaced).weight(.semibold))
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
    }

    private func errorCard(_ message: String) -> some View {
        GroupBox {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(4)
        } label: {
            Label("Error", systemImage: "xmark.circle")
                .font(.headline)
        }
    }

    private var previewCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                Text(viewModel.previewDigits)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .lineLimit(4)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Text(viewModel.modeFootnote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(4)
        } label: {
            Label("π Preview", systemImage: "textformat.123")
                .font(.headline)
        }
    }

    private var npuComputePlanCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                Label(viewModel.npuComputePlanSummary, systemImage: "point.3.connected.trianglepath.dotted")
                    .font(.subheadline)

                if let share = viewModel.npuANEShare {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text("ANE share")
                                .font(.caption.weight(.medium))
                            Spacer()
                            Text("\(Int((share * 100).rounded()))% of planned ops")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        ProgressView(value: share)
                            .tint(share >= 0.5 ? .green : (share > 0 ? .orange : .secondary))
                    }
                }

                Text("Core ML chooses CPU, GPU, or ANE per operation. This is the compile-time plan — if it says CPU, mactop’s ANE meter will stay at zero.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if !viewModel.npuComputePlanDetails.isEmpty {
                    DisclosureGroup("Per-operation breakdown", isExpanded: $viewModel.showNPUComputePlanDetails) {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(viewModel.npuComputePlanDetails, id: \.self) { line in
                                Text(line)
                                    .font(.system(.caption, design: .monospaced))
                            }
                        }
                        .padding(.top, 4)
                    }
                    .font(.caption)
                }
            }
            .padding(4)
        } label: {
            Label("Core ML Compute Plan", systemImage: "brain.head.profile")
                .font(.headline)
        }
    }

    private func deviceIcon(for device: ComputeDevice) -> String {
        switch device {
        case .cpu: "cpu"
        case .gpu: "gpu"
        case .npu: "brain"
        }
    }

    private func formattedDigits(_ count: Int) -> String {
        if count >= 1000 {
            let thousands = Double(count) / 1000.0
            if count % 1000 == 0 {
                return "\(Int(thousands))K"
            }
            return String(format: "%.1fK", thousands)
        }
        return "\(count)"
    }

    private func formatRate(_ rate: Double) -> String {
        if rate >= 1_000_000 {
            return String(format: "%.2f M/s", rate / 1_000_000)
        }
        if rate >= 1000 {
            return String(format: "%.1f K/s", rate / 1000)
        }
        return String(format: "%.0f /s", rate)
    }
}