import SwiftUI
import InkrailCore

private struct LetterMonth: Identifiable {
    let date: Date
    let pages: [Page]
    var id: Date { date }
}

private struct LetterHistory: Identifiable {
    let id: UUID
    let report: LoadReport
}

@MainActor
private struct VersionBrowser: View {
    let report: LoadReport
    let openCopy: (Page) -> Void
    @Environment(\.dismiss) private var dismiss
    @InkrailState private var selection = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Earlier versions").font(.headline)
            if !report.warnings.isEmpty {
                Text(report.warnings.joined(separator: "\n")).font(.callout).foregroundStyle(.secondary)
            }
            if report.pages.isEmpty {
                Text("No earlier versions are available for this letter.")
            } else {
                let page = report.pages[selection]
                Picker("Version", selection: $selection) {
                    ForEach(report.pages.indices, id: \.self) { index in
                        let version = report.pages[index]
                        let count = version.wordCount
                        let words = count == 1 ? "1 word" : "\(count) words"
                        Text("\(index + 1) · \(version.modifiedAt.formatted(date: .abbreviated, time: .standard)) · \(words)")
                            .tag(index)
                    }
                }
                Text(page.title).lineLimit(1).font(.headline)
                ScrollView {
                    let sheets = page.sheets
                    VStack(alignment: .leading) {
                        ForEach(sheets.indices, id: \.self) { index in
                            let sheet = sheets[index]
                            if index > 0 { Divider() }
                            Text(verbatim: sheet.text)
                                .font(.custom("Courier", size: 13))
                                .textSelection(.enabled)
                            ForEach(0..<((sheet.polaroids.count + 1) / 2), id: \.self) { row in
                                PolaroidRow(photos: Array(sheet.polaroids.dropFirst(2 * row).prefix(2)))
                                    .frame(maxWidth: .infinity)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                }
                .id(selection)
                .frame(height: 260)
                .background(DeskPalette.paper)
                .foregroundColor(DeskPalette.ink)
                Text("Open a copy as a new letter. Your current version stays in the letter box.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                if !report.pages.isEmpty {
                    Button("Open Copy") { openCopy(report.pages[selection]) }
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(22)
        .frame(maxWidth: 480)
    }
}

@MainActor
struct LetterBox: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @InkrailState private var search = ""
    @InkrailState private var showDeleted = false
    @InkrailState private var deleted: [Page] = []
    @InkrailState private var pageToDelete: Page?
    @InkrailState private var pageToRename: Page?
    @InkrailState private var history: LetterHistory?
    @InkrailState private var titleDraft = ""

    private var groups: [LetterMonth] {
        let source = showDeleted ? deleted : model.pages
        let filtered = source.filter { page in
            search.isEmpty || page.privateTitle?.localizedCaseInsensitiveContains(search) == true
                || page.text.localizedCaseInsensitiveContains(search)
                || page.polaroids.contains { $0.caption.localizedCaseInsensitiveContains(search) }
        }
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: filtered) { page in
            calendar.date(from: calendar.dateComponents([.year, .month], from: page.modifiedAt)) ?? page.modifiedAt
        }
        return grouped.keys.sorted(by: >).map { date in
            LetterMonth(date: date, pages: (grouped[date] ?? []).sorted { $0.modifiedAt > $1.modifiedAt })
        }
    }

    var body: some View {
        ZStack {
            DeskPalette.paper
            Image("paper-grain", bundle: InkrailResources.bundle).resizable(resizingMode: .tile).opacity(0.25)
            VStack(alignment: .leading, spacing: 22) {
                HStack {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(showDeleted ? "Recently deleted." : "Your letter box.")
                            .font(.custom("Courier", size: 24))
                        Text(showDeleted ? "Restorable for 30 days, then permanently deleted." : "Everything you left on the page.")
                            .font(.custom("Courier", size: 11)).foregroundColor(DeskPalette.mutedInk)
                    }
                    Spacer()
                    Button("Done") { dismiss() }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
                }
                HStack {
                    Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundColor(DeskPalette.mutedInk)
                    TextField("Find a word, find a letter…", text: $search)
                        .textFieldStyle(.plain).font(.custom("Courier", size: 13))
                    if !search.isEmpty {
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).accessibilityLabel("Clear search")
                    }
                }
                .padding(.vertical, 11)
                .overlay(alignment: .bottom) { Rectangle().fill(DeskPalette.ink.opacity(0.2)).frame(height: 0.5) }
                if showDeleted, let warning = model.trashMaintenanceWarning {
                    Text(warning).font(.system(size: 11))
                        .foregroundColor(DeskPalette.mutedInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 26) {
                        if groups.isEmpty {
                            Text(showDeleted && search.isEmpty ? "No recently deleted letters." : "No letters found.")
                                .font(.custom("Courier", size: 13)).foregroundColor(DeskPalette.mutedInk)
                                .padding(.vertical, 36)
                        }
                        ForEach(groups) { group in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(group.date.formatted(.dateTime.month(.wide).year()).uppercased())
                                    .font(.custom("Courier", size: 10)).tracking(1.4)
                                    .foregroundColor(DeskPalette.mutedInk).padding(.bottom, 8)
                                ForEach(group.pages) { page in row(page) }
                            }
                        }
                    }
                }
                HStack {
                    Button(showDeleted ? "Back to letters" : "Recently deleted") {
                        search = ""
                        showDeleted.toggle()
                        if showDeleted { deleted = model.deletedPages() }
                    }
                    .buttonStyle(.plain).font(.custom("Courier", size: 11))
                    Spacer()
                    if !showDeleted {
                        Button("Import") { model.importText() }.buttonStyle(.plain)
                        Button("+ New letter") { model.createPage() }
                            .buttonStyle(.plain).padding(.leading, 16)
                    }
                }
                .font(.custom("Courier", size: 12))
            }
            .padding(32)
        }
        .foregroundColor(DeskPalette.ink)
        #if os(iOS)
        .modifier(ImportLetter(files: model.files, fromLibrary: true))
        #else
        .frame(width: 640, height: 690)
        #endif
        .preferredColorScheme(.light)
        .onChange(of: model.trashRevision) { _ in
            if showDeleted { deleted = model.deletedPages() }
        }
        .sheet(item: $history) { item in
            VersionBrowser(report: item.report) { version in
                history = nil
                model.openCopy(of: version)
            }
        }
        .sheet(item: $pageToRename) { page in
            let save = {
                model.rename(page.id, to: titleDraft)
                pageToRename = nil
            }
            VStack(alignment: .leading, spacing: 12) {
                Text("Rename letter").font(.headline)
                TextField("Private title", text: $titleDraft)
                    .accessibilityLabel("Private title")
                    .onSubmit(save)
                Text("This title appears only in your letter box. Leave it blank to use the first line.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button("Cancel") { pageToRename = nil }
                        .keyboardShortcut(.cancelAction)
                    Button("Save", action: save)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
            .frame(width: 340)
        }
        .alert("Your writing", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK") { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
        .alert("Move this letter to Recently Deleted?", isPresented: Binding(
            get: { pageToDelete != nil }, set: { if !$0 { pageToDelete = nil } }
        )) {
            Button("Cancel", role: .cancel) { pageToDelete = nil }
            Button("Move Letter", role: .destructive) {
                if let pageToDelete { model.moveToTrash(pageToDelete.id) }
                pageToDelete = nil
            }
        } message: { Text("You can restore it from the letter box for 30 days. After that, it will be permanently deleted.") }
    }

    private func row(_ page: Page) -> some View {
        let photos = page.polaroids
        let excerpt = page.preview
        let preview = excerpt.isEmpty && !photos.isEmpty
            ? photos.first(where: { !$0.caption.isEmpty })?.caption ?? "Photo letter"
            : excerpt
        let count = page.sheetCount
        let summary = VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(page.title).font(.custom("Courier", size: 14)).lineLimit(1)
                Spacer()
                if !photos.isEmpty {
                    Label("\(photos.count)", systemImage: "photo")
                        .font(.custom("Courier", size: 11)).foregroundColor(DeskPalette.mutedInk)
                }
                if count > 1 {
                    Text("\(count) pages")
                        .font(.custom("Courier", size: 11)).foregroundColor(DeskPalette.mutedInk)
                        .fixedSize()
                }
                Text(page.modifiedAt.formatted(.dateTime.day()))
                    .font(.custom("Courier", size: 11)).foregroundColor(DeskPalette.mutedInk)
            }
            Text(preview.isEmpty ? "An unwritten page." : preview)
                .font(.custom("Courier", size: 11)).lineSpacing(3)
                .foregroundColor(DeskPalette.mutedInk)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        return HStack(alignment: .top, spacing: 14) {
            if showDeleted {
                summary.accessibilityElement(children: .combine)
                Button("Restore") {
                    model.restore(page.id)
                    deleted = model.deletedPages()
                }.buttonStyle(.plain).font(.custom("Courier", size: 11)).accessibilityLabel("Restore \(page.title)")
            } else {
                Button { model.select(page.id) } label: { summary }
                    .buttonStyle(.plain)
                    .accessibilityLabel(count > 1 ? "Open \(page.title), \(count) pages" : "Open \(page.title)")
                    .contextMenu { renameAction(for: page) }
                    .accessibilityActions { renameAction(for: page) }
                Button {
                    if let report = model.earlierVersions(page.id) {
                        history = LetterHistory(id: page.id, report: report)
                    }
                } label: {
                    Image(systemName: "clock.arrow.circlepath").font(.system(size: 13)).foregroundColor(DeskPalette.mutedInk)
                        #if os(iOS)
                        .frame(width: 36, height: 40).contentShape(Rectangle())
                        #endif
                }
                .buttonStyle(.plain).help("Earlier versions").accessibilityLabel("Earlier versions of \(page.title)")
                Button { pageToDelete = page } label: {
                    Image(systemName: "trash").font(.system(size: 12)).foregroundColor(DeskPalette.mutedInk.opacity(0.6))
                        #if os(iOS)
                        .frame(width: 36, height: 40).contentShape(Rectangle())
                        #endif
                }
                .buttonStyle(.plain).help("Move to Recently Deleted").accessibilityLabel("Delete \(page.title)")
            }
        }
        .padding(.vertical, 13)
        .padding(.horizontal, 12)
        .background(RoundedRectangle(cornerRadius: 3).fill(page.id == model.selectedID && !showDeleted ? Color.black.opacity(0.035) : .clear))
        .overlay(alignment: .bottom) { Rectangle().fill(DeskPalette.ink.opacity(0.10)).frame(height: 0.5) }
    }

    @ViewBuilder
    private func renameAction(for page: Page) -> some View {
        if !showDeleted {
            Button("Rename…") {
                titleDraft = page.privateTitle ?? ""
                pageToRename = page
            }
        }
    }
}
