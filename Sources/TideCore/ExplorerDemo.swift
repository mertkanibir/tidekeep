/// Fictional duplicate groups for the walkthrough, independent of Sample.report().
/// No scanner, folder grant, content reader or file identity is involved.
public enum ExplorerDemo {
    public static let comparison: ComparisonReport = {
        func file(_ path: String, _ allocated: UInt64, _ logical: UInt64) -> Item {
            Item(path: path, bytes: allocated, logical: logical, files: 1, directory: false)
        }
        let film = ContentGroup(items: [
            file("Example/Exports/Blue hour.mov", 1_280_000_000, 1_279_998_650),
            file("Example/Festival/Opening.mov", 1_280_000_000, 1_279_998_650),
            file("Example/Screening/Blue hour.mov", 1_280_000_000, 1_279_998_650),
        ])
        let atlas = ContentGroup(items: [
            file("Example/Art/Atlas.psd", 174_002_176, 173_999_920),
            file("Example/Print/Atlas.psd", 116_002_816, 173_999_920),
        ])
        return ComparisonReport(groups: [film, atlas], considered: 8, compared: 5, skipped: 1)
    }()
}
