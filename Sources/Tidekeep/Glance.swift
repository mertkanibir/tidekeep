import SwiftUI

/// An optional menu bar companion. Refreshes capacity only when requested
/// or opened. It never initiates a background scan or a cleanup.
struct Glance: View {
    let model: Workspace
    @Environment(\.openWindow) private var openWindow
    #if GALLERY
    @State private var volume = VolumeInfo.example
    #else
    @State private var volume = VolumeInfo.local()
    #endif
    @AppStorage("appearance") private var appearance = Appearance.automatic

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack(alignment: .leading) {
                Harbor()
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 6) {
                        CrestMark().frame(width: 17, height: 14)
                        Text("Tidekeep")
                    }
                    .font(.system(size: 12, weight: .semibold))
                    if volume.total > 0 {
                        Text(Format.size(volume.available))
                            .font(.system(size: 32, weight: .semibold, design: .rounded))
                            .monospacedDigit().contentTransition(.numericText())
                        Text("Available on this Mac").font(.caption)
                    }
                }.foregroundStyle(.white).padding(.leading, 17)
            }.frame(height: 118).clipShape(RoundedRectangle(cornerRadius: 16))
            VStack(spacing: 9) {
                if volume.total > 0 {
                    HStack {
                        Label(volume.name, systemImage: "internaldrive").lineLimit(1)
                        Spacer()
                        Text("\(Format.size(volume.total)) total").captionStyle()
                    }
                    GeometryReader { area in
                        Capsule().fill(Color.ink.opacity(0.10)).overlay(alignment: .leading) {
                            Capsule().fill(Color.violet).frame(width: area.size.width * volume.fraction)
                        }
                    }.frame(height: 7)
                        .accessibilityElement(children: .ignore).accessibilityLabel("Disk usage")
                        .accessibilityValue(volume.fraction.formatted(.percent.precision(.fractionLength(1))))
                }
                if model.active {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text(model.operationTitle)
                        Spacer()
                        Button(model.stopTitle) { model.stop() }.disabled(model.isStopping)
                    }
                } else if let report = model.report {
                    HStack {
                        Label(model.isSample ? "Sample folder" : "Current folder", systemImage: "folder")
                        Spacer()
                        Text("\(Format.size(report.bytes)) allocated").captionStyle()
                    }
                    HStack {
                        Label("Selected", systemImage: "tray")
                        Spacer()
                        Text("\(model.selected.count) caches").captionStyle()
                    }
                }
            }.padding(.horizontal, 5)
            Button {
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            } label: {
                Text("Open Tidekeep").frame(maxWidth: .infinity)
            }.buttonStyle(PillButton())
            HStack {
                Button {
                    volume = .local()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                Spacer()
                Button("Quit Tidekeep") { NSApp.terminate(nil) }
                    .disabled(model.active)
            }.buttonStyle(.plain).foregroundStyle(Color.muted).font(.callout)
                .padding(.horizontal, 6)
        }.padding(14).frame(width: 343)
            .background { OceanGlass() }
            .foregroundStyle(Color.ink)
            #if !GALLERY
        .onAppear { volume = .local() }
            #endif
            .preferredColorScheme(appearance.scheme)
    }
}
