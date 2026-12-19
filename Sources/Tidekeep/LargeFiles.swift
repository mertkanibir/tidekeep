import SwiftUI
import TideCore

struct LargeFilesScreen: View {
    @Bindable var model: Workspace
    @State private var prompt = false

    var body: some View {
        if let report = model.report, !report.largeFiles.isEmpty {
            let items = report.largeFiles.filter { model.query.isEmpty || $0.path.localizedCaseInsensitiveContains(model.query) }
            VStack(alignment:.leading,spacing:18) {
                if !model.isSample {
                    HStack(spacing:14) {
                        TileIcon(symbol:"doc.on.doc.fill",tint:.iris,size:45)
                        VStack(alignment:.leading,spacing:4) {
                            Text("Check for matching data").font(.headline)
                            Text("Compare the largest scanned files locally. Files stay in place.")
                                .captionStyle()
                        }
                        Spacer()
                        Button("Compare \(report.largeFiles.count) files") { prompt = true }
                            .buttonStyle(PillButton()).disabled(report.largeFiles.count < 2)
                    }
                    .padding(18).surface()
                    .confirmationDialog("Compare the largest scanned files?",isPresented:$prompt,titleVisibility:.visible) {
                        Button("Compare file contents") { model.compareFiles() }
                        Button("Cancel",role:.cancel) {}
                    } message: {
                        Text("Tidekeep will read same-size local files from the full large-file list, including filtered rows, and compare their data bytes. This may take time. Nothing is uploaded or moved.")
                    }
                }
                if let result = model.comparison {
                    results(result)
                }
                HStack {
                    FilterField(text:$model.query)
                    Spacer()
                    Text("\(items.count) of \(report.largeFiles.count) largest files").captionStyle()
                }
                VStack(spacing:0) {
                    if items.isEmpty { Text("No files match your search.").captionStyle().padding(32) }
                    LazyVStack(spacing:0) {
                        ForEach(items) { item in
                            file(item)
                            if item.id != items.last?.id { Divider().padding(.leading,18) }
                        }
                    }
                }.surface()
                Note(text:"Up to 100 files ranked by allocated size. A shared file may only appear once. Use Finder to inspect the original.")
            }
        } else {
            EmptyPanel(model:model,symbol:"doc.text.magnifyingglass",title:"Find the largest files",
                       description:"Explore up to 100 large local files. Large files are never selected for cleanup.")
        }
    }

    private func results(_ result: ComparisonReport) -> some View {
        VStack(alignment:.leading,spacing:11) {
            SectionTitle(result.groups.isEmpty ? "No data matches found" : "Matching data") {
                Tag(text:"Read only",symbol:"lock.fill",tint:.lagoon)
            }
            Text("\(result.compared) compared · \(result.unpaired) unique lengths · \(result.skipped) skipped").captionStyle()
            ForEach(result.groups) { group in
                Divider()
                Text("\(group.items.count) files · \(Format.size(group.logicalBytes)) each").font(.headline)
                ForEach(group.items) { item in file(item) }
            }
            Note(text:"Only regular file data was compared at that moment. Resource forks, metadata and the purpose of each copy may differ.")
        }.padding(18).surface()
    }

    private func file(_ item: Item) -> some View {
        let url = URL(fileURLWithPath:item.path,relativeTo:URL(fileURLWithPath:"/",isDirectory:true))
        let symbol = switch url.pathExtension.lowercased() {
        case "mp4","mkv","mov","avi","m4v": "film.fill"
        case "jpeg","jpg","png","heic","exr","tiff","gif","svg": "photo.fill"
        case "zip","rar","dmg","gz","7z": "archivebox.fill"
        case "wav","mp3","aiff","m4a": "waveform"
        default: "doc.fill"
        }
        return HStack(spacing:14) {
            TileIcon(symbol:symbol,tint:.ocean,size:35)
            VStack(alignment:.leading,spacing:5) {
                Text(url.lastPathComponent).font(.system(size:13.5,weight:.semibold))
                    .lineLimit(1).truncationMode(.middle)
                Text(item.path).captionStyle().lineLimit(1).truncationMode(.middle)
            }.help(item.path)
            Spacer()
            Text(Format.size(item.bytes)).fontWeight(.semibold).monospacedDigit()
                .help("Logical size: " + Format.size(item.logical))
            if !model.isSample { RevealButton(model:model,path:item.path) }
        }.padding(.horizontal,18).frame(height:66)
    }
}
