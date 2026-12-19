import SwiftUI
import TideCore

private enum MapStyle: String, CaseIterable {
    case rings = "Ring", tiles = "Treemap"
}

struct StorageMap: View {
    let model: Workspace
    @State private var parent: Item?
    @State private var hover: Int?
    @State private var selected: Int?
    @State private var style: MapStyle = .rings
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        if let report = model.report {
            let bytes = parent?.bytes ?? report.bytes
            let items = parent?.children ?? report.items
            let slices = StorageSlice.slices(items,total:bytes)
            VStack(alignment:.leading,spacing:17) {
                HStack {
                    Button { enter(nil) } label: {
                        Label(model.folderName,systemImage:"folder.fill").lineLimit(1)
                    }.actionStyle().disabled(parent == nil)
                    if let parent {
                        Image(systemName:"chevron.right").font(.caption).foregroundStyle(Color.muted)
                        Text(parent.path).lineLimit(1).truncationMode(.middle).bold()
                    }
                    Spacer()
                    Picker("Map style",selection:$style) {
                        ForEach(MapStyle.allCases,id:\.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }.labelsHidden().pickerStyle(.segmented).frame(width:178)
                }
                if slices.isEmpty {
                    EmptyPanel(model:model,symbol:"circle.dotted",title:"No allocated data",
                               description:"There are no measured file blocks to map in this folder.")
                } else {
                    chart(slices,bytes:bytes)
                    VStack(alignment:.leading,spacing:15) {
                        SectionTitle("By allocation") {
                            Text("Largest \(items.count) entries").captionStyle()
                        }
                        LazyVStack(spacing:2) {
                            ForEach(items,id:\.path) { item in
                                line(item,total:bytes)
                            }
                        }
                    }.padding(20).surface()
                }
            }
        } else {
            EmptyPanel(model:model,symbol:"chart.pie.fill",title:"See where the space goes",
                       description:"Scan a folder to compare its largest entries and explore one level deeper.")
        }
    }

    private func enter(_ next: Item?) {
        withAnimation(reduce ? nil : .spring(duration:0.38,bounce:0.10)) {
            parent = next
            hover = nil
            selected = nil
        }
    }

    private func pick(_ slice: StorageSlice) {
        if let item = slice.item, !item.children.isEmpty && parent == nil {
            enter(item)
        } else {
            selected = selected == slice.id ? nil : slice.id
        }
    }

    private func chart(_ slices: [StorageSlice], bytes: UInt64) -> some View {
        let focus = hover ?? selected
        let highlight = slices.first { $0.id == focus }
        return VStack(spacing:16) {
            HStack(spacing:24) {
                Group {
                    if style == .rings {
                        ring(slices,total:bytes,highlight:highlight)
                    } else {
                        tiles(slices,highlight:highlight)
                    }
                }
                .frame(maxWidth:.infinity).frame(height:302)
                .id((parent?.path ?? "") + style.rawValue)
                .transition(reduce ? .identity : .opacity.combined(with:.scale(scale:0.94)))
                VStack(spacing:5) {
                    ForEach(slices) { slice in
                        let active = slice.id == focus
                        Button { pick(slice) } label: {
                            HStack(spacing:10) {
                                Circle().fill(Color.plot[slice.id]).frame(width:10,height:10)
                                Text(label(slice)).lineLimit(1).truncationMode(.middle)
                                Spacer(minLength:5)
                                Text(Format.size(slice.bytes)).monospacedDigit().fontWeight(.medium)
                                Image(systemName:canEnter(slice) ? "chevron.right" : "circle.fill")
                                    .font(.system(size:10,weight:.semibold)).foregroundStyle(Color.muted)
                                    .opacity(canEnter(slice) ? 1 : 0)
                            }.padding(.horizontal,10).frame(height:32)
                            .background(active ? Color.soft : Color.clear,in:RoundedRectangle(cornerRadius:9))
                        }
                        .buttonStyle(PressStyle()).onHover { hover = $0 ? slice.id : nil }
                        .accessibilityLabel(label(slice))
                        .accessibilityValue(Format.size(slice.bytes) + ", " + slice.fraction.formatted(.percent.precision(.fractionLength(1))))
                        .accessibilityHint(canEnter(slice) ? "Explore folder contents" : "Highlight this segment")
                        .accessibilityAddTraits(selected == slice.id ? .isSelected : [])
                    }
                }.frame(minWidth:245,maxWidth:365)
            }
            Divider()
            HStack(spacing:10) {
                Image(systemName:"square.stack.3d.up").foregroundStyle(Color.ocean)
                if let highlight {
                    Text(highlight.item?.path ?? "Remaining entries").lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(highlight.fraction.formatted(.percent.precision(.fractionLength(1))))
                        .fontWeight(.semibold).monospacedDigit()
                } else {
                    Text(parent == nil ? "Select a folder with a chevron to explore its contents." :
                             "Showing the largest entries inside this folder.")
                    Spacer()
                    Text("\(Format.size(bytes)) allocated").monospacedDigit()
                }
            }.captionStyle()
        }
        .padding(22).surface(20)
        .animation(reduce ? nil : .snappy(duration:0.24),value:focus)
        .animation(reduce ? nil : .smooth(duration:0.32),value:style)
    }

    private func label(_ slice: StorageSlice) -> String {
        guard let item = slice.item else { return "Other" }
        if let parent { return String(item.path.dropFirst(parent.path.count + 1)) }
        return item.path
    }
    private func canEnter(_ slice: StorageSlice) -> Bool {
        parent == nil && slice.item?.children.isEmpty == false
    }

    private func ring(_ slices: [StorageSlice], total: UInt64, highlight: StorageSlice?) -> some View {
        ZStack {
            ForEach(slices) { slice in
                let active = slice.id == highlight?.id
                let gap = slices.count == 1 ? 0 : min(0.002,slice.fraction*0.08)
                let curve = Circle().trim(from:slice.start+gap,to:slice.end-gap)
                curve.stroke(Color.plot[slice.id].gradient,style:StrokeStyle(lineWidth:active ? 47 : 38))
                    .contentShape(curve.stroke(lineWidth:48))
                    .rotationEffect(.degrees(-90))
                    .opacity(highlight == nil || active ? 1 : 0.52)
                    .onHover { hovered in
                        if hovered { hover = slice.id } else if hover == slice.id { hover = nil }
                    }.onTapGesture { pick(slice) }
            }
            VStack(spacing:4) {
                Text(highlight.map(label) ?? "Allocated")
                    .font(.system(size:12.5,weight:.semibold)).foregroundStyle(Color.muted)
                    .lineLimit(1).truncationMode(.middle)
                Text(Format.size(highlight?.bytes ?? total))
                    .font(.system(size:28,weight:.bold,design:.rounded)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .contentTransition(.numericText())
                if let highlight {
                    Text(highlight.fraction.formatted(.percent.precision(.fractionLength(1))))
                        .captionStyle()
                }
            }.frame(width:154).allowsHitTesting(false)
        }.frame(width:239,height:239)
        .accessibilityHidden(true)
    }

    private func tiles(_ slices: [StorageSlice], highlight: StorageSlice?) -> some View {
        GeometryReader { geo in
            let boxes = StorageSlice.rectangles(slices,in:CGRect(origin:.zero,size:geo.size))
            ForEach(slices) { slice in
                let box = boxes[slice.id]
                let active = slice.id == highlight?.id
                if box.width > 4 && box.height > 4 {
                    RoundedRectangle(cornerRadius:min(12,box.height*0.2))
                        .fill(Color.plot[slice.id].gradient)
                        .overlay {
                            RoundedRectangle(cornerRadius:min(12,box.height*0.2)).fill(.black.opacity(0.42))
                        }
                        .overlay(alignment:.bottomLeading) {
                            if box.width > 61 && box.height > 29 {
                                VStack(alignment:.leading,spacing:3) {
                                    Text(label(slice)).font(.system(size:12,weight:.semibold))
                                    if box.height > 56 { Text(Format.size(slice.bytes)).font(.caption) }
                                }
                                .foregroundStyle(.white).lineLimit(1).padding(9)
                            }
                        }
                        .frame(width:box.width-4,height:box.height-4)
                        .position(x:box.midX,y:box.midY)
                        .opacity(highlight == nil || active ? 1 : 0.6)
                        .onTapGesture { pick(slice) }
                        .onHover { hovered in
                            if hovered { hover = slice.id } else if hover == slice.id { hover = nil }
                        }
                }
            }
        }.accessibilityHidden(true)
    }

    private func line(_ item: Item, total: UInt64) -> some View {
        let enters = parent == nil && !item.children.isEmpty
        return HStack(spacing:12) {
            Image(systemName:item.directory ? "folder.fill" : "doc.fill").foregroundStyle(Color.ocean)
            Text(parent == nil ? item.path : String(item.path.split(separator:"/").last ?? ""))
                .lineLimit(1).truncationMode(.middle).help(item.path)
            Spacer()
            Text(Format.size(item.bytes)).monospacedDigit().frame(width:82,alignment:.trailing)
            Text((Double(item.bytes)/Double(max(1,total))).formatted(.percent.precision(.fractionLength(1))))
                .captionStyle().monospacedDigit().frame(width:58,alignment:.trailing)
            if enters {
                Button { enter(item) } label: { Image(systemName:"chevron.right.circle") }
                    .buttonStyle(.plain).foregroundStyle(Color.ocean).help("Explore contents")
                    .accessibilityLabel("Explore \(item.path)")
            } else if !model.isSample {
                RevealButton(model:model,path:item.path)
            } else { Color.clear.frame(width:17) }
        }.frame(height:35)
    }
}

struct RevealButton: View {
    let model: Workspace
    let path: String
    var body: some View {
        Button { model.reveal(path) } label: {
            Image(systemName:"magnifyingglass").frame(width:24,height:24)
        }.buttonStyle(PressStyle()).disabled(model.isSample)
            .foregroundStyle(Color.muted).help("Reveal in Finder").accessibilityLabel("Reveal \(path) in Finder")
    }
}
