import SwiftUI
import TideCore

struct PanelContent: View {
    let model: Workspace
    let panel: Panel
    var embedded = false
    @Environment(\.compactStage) private var compact
    @AppStorage("appearance") private var appearance = Appearance.automatic
    @AppStorage("menuBar") private var menuBar = false
    @AppStorage("animateWater") private var animateWater = true
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        Group {
            switch panel {
            case .confirmation(let approval): ApprovalSheet(model: model, draft: approval)
            case .details(let cache): cacheDetails(cache)
            case .coverage: coverage
            case .preferences: settings
            case .about: about
            case .guide: HelpGuide(close: { model.dismissPanel() })
            case .quickOpen: QuickOpen(model: model)
            case .policy: PolicyLab(close: { model.dismissPanel() })
            }
        }
        .foregroundStyle(Color.ink)
        .background {
            if !embedded {
                OceanGlass().ignoresSafeArea()
            }
        }
        .preferredColorScheme(appearance.scheme)
    }

    private func heading(_ title: String) -> some View {
        HStack {
            if embedded && panel.placement == .detail {
                Button {
                    model.dismissPanel()
                } label: {
                    Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold))
                        .frame(width: 30, height: 30).background(Color.card.opacity(0.42), in: Circle())
                }.buttonStyle(PressStyle()).accessibilityLabel("Back")
            }
            Text(title).font(.system(size: panel.placement == .workspace ? 30 : 20, weight: .semibold))
                .tracking(-0.5).accessibilityAddTraits(.isHeader)
            Spacer()
            Button {
                model.dismissPanel()
            } label: {
                Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(Color.muted)
            }.keyboardShortcut(.cancelAction).buttonStyle(.plain).accessibilityLabel("Close")
        }
    }

    private func cacheDetails(_ cache: Candidate) -> some View {
        let tool = ToolKind(cache.kind)
        let pinned = model.protected.contains(cache.path)
        let inherited = model.pinCoverage.inheritedPaths.contains(cache.path)
        return VStack(alignment: .leading, spacing: 16) {
            heading("Cache details")
            HStack(spacing: 12) {
                TileIcon(symbol: tool.symbol, tint: tool.color, size: 48)
                VStack(alignment: .leading, spacing: 5) {
                    Text(cache.project).font(.title3.bold()).lineLimit(2)
                    Text(tool.title).captionStyle()
                }
                Spacer()
                Tag(
                    text: pinned
                        ? "Protected" : cache.eligible && model.canReview ? "Reviewable" : "Inspect only",
                    tint: pinned ? .iris : cache.eligible && model.canReview ? .lagoon : .muted)
            }
            ScrollView {
                FullPath(model: model, path: cache.path)
            }.frame(maxHeight: 108).fixedSize(horizontal: false, vertical: true)
            Divider()
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 11) {
                dataRow("Allocated size", Format.size(cache.bytes))
                dataRow("Logical size", Format.size(cache.logical))
                dataRow("Files", cache.files.formatted())
                dataRow(
                    "Most recent write",
                    cache.modified > 0
                        ? Date(timeIntervalSince1970: Double(cache.modified)).formatted(
                            date: .abbreviated, time: .shortened) : "Unknown")
            }
            Divider()
            Note(symbol: "info.circle", text: cache.reason, tint: cache.eligible ? .lagoon : .muted)
            if inherited {
                Note(
                    symbol: "lock.fill",
                    text:
                        "An enclosing cache is protected. Return to the folder where you pinned it to change its protection.",
                    tint: .iris)
            } else if model.pinCoverage.partialPaths.contains(cache.path) {
                Note(
                    symbol: "pin.fill",
                    text:
                        "A pin matched this location or file identity. Removing it here preserves protection for a renamed or replaced cache elsewhere.",
                    tint: .iris)
            }
            if !cache.eligible || model.isSample {
                Note(symbol: "arrow.triangle.2.circlepath", text: tool.impact)
            }
            if !embedded { CacheActions(model: model, cache: cache) }
        }.padding(compact ? 22 : (embedded ? 30 : 26)).frame(width: embedded ? nil : 525)
    }

    private func dataRow(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(Color.muted)
            Text(value).fontWeight(.medium).monospacedDigit()
        }
    }

    private var coverage: some View {
        VStack(alignment: .leading, spacing: 16) {
            heading("Scan coverage")
            if let report = model.report {
                Text(report.root).font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled).lineLimit(4).truncationMode(.middle)
                Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 10) {
                    dataRow("Files", report.files.formatted())
                    dataRow("Directories", report.folders.formatted())
                    dataRow("Allocated", Format.size(report.bytes))
                    dataRow("Logical", Format.size(report.logical))
                    dataRow("Skipped", report.skipped.formatted())
                }
                if !report.complete {
                    Note(symbol: "exclamationmark.triangle", text: report.message, tint: .amber)
                }
                if !report.warnings.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(report.warnings.enumerated()), id: \.offset) { _, warning in
                                Note(symbol: "minus.circle", text: warning)
                            }
                        }
                    }.frame(maxHeight: 148).fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                Note(
                    text:
                        "The scanner stays on the selected volume. It skips symbolic links, known cloud locations, protected folders and unsupported items. Sizes reflect the entries it could inspect."
                )
                Note(
                    symbol: "square.stack.3d.up",
                    text:
                        "Hard links are counted once. APFS clones can still share blocks. Map details are capped at 200 top entries and 40 children each."
                )
            }
        }.padding(embedded ? 30 : 26).frame(width: embedded ? nil : 520)
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: compact ? 15 : 20) {
            heading("Settings")
            AppearancePicker(selection: $appearance)
            preference(
                "water.waves", "Animate the coast",
                reduce
                    ? "Reduce Motion is enabled in macOS."
                    : "Pauses in Low Power Mode or when Tidekeep is inactive.",
                $animateWater
            ).disabled(reduce)
            preference(
                "menubar.rectangle", "Show in the menu bar",
                "Check disk capacity on demand. No background scans.", $menuBar)
            Divider()
            Text("Privacy & storage").font(.system(size: 17, weight: .semibold))
            Note(
                symbol: "folder.badge.person.crop",
                text:
                    "Folder access lasts until you close the folder, choose another location or quit. No folder bookmarks are saved."
            )
            Note(
                symbol: "pin",
                text:
                    "\(model.savedCount) saved protections. Pins store local hashes of paths and file identities. Rescan the relevant location to unpin individual caches."
            )
            Note(
                symbol: "clock",
                text:
                    "Activity keeps redacted receipts locally for 30 days. Clear them in Activity. No account or network connection is needed."
            )
            HStack(spacing: 20) {
                Button("About Tidekeep") { model.panel = .about }.actionStyle()
                Button("User guide") { model.panel = .guide }.actionStyle()
                Spacer()
                Button("Try the decision simulator") { model.panel = .policy }.actionStyle()
            }
        }.padding(compact ? 23 : 30).frame(maxWidth: .infinity, alignment: .topLeading)
    }
    private func preference(_ symbol: String, _ title: String, _ subtitle: String, _ binding: Binding<Bool>)
        -> some View
    {
        HStack(spacing: 12) {
            TileIcon(symbol: symbol, size: 36)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 15, weight: .medium))
                Text(subtitle).captionStyle()
            }
            Spacer()
            Toggle(title, isOn: binding).labelsHidden().toggleStyle(.switch)
        }
    }

    private var appIcon: NSImage {
        Bundle.main.url(forResource: "Tidekeep", withExtension: "icns")
            .flatMap(NSImage.init(contentsOf:)) ?? NSApp.applicationIconImage
    }
    private var about: some View {
        VStack(alignment: .leading, spacing: 15) {
            heading("About Tidekeep")
            ZStack {
                WaterPlate()
                Image(nsImage: appIcon).resizable().scaledToFit().frame(
                    width: 114, height: 114
                )
                .shadow(color: .black.opacity(0.28), radius: 12, y: 6)
            }.frame(height: 170).clipShape(RoundedRectangle(cornerRadius: 22))
            Text("Tidekeep 0.3.0 · Preview").font(.headline)
            Text("A native storage explorer by Mert Kanıbir.").foregroundStyle(Color.muted)
            Note(
                symbol: "gearshape.2",
                text:
                    "SwiftUI presents your files and Rust reads storage metadata. Only separately approved cleanup uses the macOS Trash."
            )
            Note(
                symbol: "function",
                text:
                    "The repository contains an experimental Rattle model of the review policy. It does not verify the macOS app."
            )
            Link(
                "Source and documentation", destination: URL(string: "https://github.com/mertkanibir/tidekeep")!
            )
        }.padding(30).frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// Keep the inspection controls in the same place even for long paths and
/// explanations that make the details scroll.
struct CacheActions: View {
    let model: Workspace
    let cache: Candidate
    var body: some View {
        let pinned = model.protected.contains(cache.path)
        let inherited = model.pinCoverage.inheritedPaths.contains(cache.path)
        HStack(spacing: 17) {
            Button {
                model.toggleProtection(cache)
            } label: {
                Label(pinned ? "Remove pin" : "Protect", systemImage: pinned ? "pin.slash" : "pin")
            }.actionStyle().disabled(inherited || (!model.pinStoreAvailable && !model.isSample))
            Spacer()
            if !model.isSample {
                Button("Reveal in Finder") { model.reveal(cache.path) }.buttonStyle(GlassPill())
            }
            if !pinned && cache.eligible && model.canReview {
                Button(model.selected.contains(cache.path) ? "Deselect" : "Select for review") {
                    model.toggleSelection(cache)
                    model.panel = nil
                }.buttonStyle(PillButton())
            } else {
                Button("Done") { model.dismissPanel() }.buttonStyle(PillButton())
            }
        }
    }
}
