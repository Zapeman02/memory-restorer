import SnapCore
import SwiftUI

struct LibraryView: View {
    @Environment(Library.self) private var library

    var body: some View {
        TabView {
            Tab("Album", systemImage: "photo.on.rectangle") { AlbumView() }
            Tab("Swipe", systemImage: "hand.draw") { SwipeStartView() }
            Tab("Unsure", systemImage: "questionmark.circle") { UnsureView() }
                .badge(library.unsure.count)
        }
        .tint(.primary)
    }
}

struct AlbumView: View {
    @Environment(Library.self) private var library
    @State private var progress = 0.0
    @State private var opened: Memory?
    @State private var isSelecting = false
    @State private var selection: Set<Memory.ID> = []
    @State private var showsSave = false
    @State private var showsImports = false
    @State private var showsRemoved = false
    @State private var asksToRemove = false
    @State private var dragSelection = DragSelection()

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                grid
                    .overlay(alignment: .trailing) {
                        TimelineScrubber(memories: library.album, progress: progress) { memory in
                            proxy.scrollTo(memory.id, anchor: UnitPoint(x: 0.5, y: 0.08))
                        }
                    }
            }
            .safeAreaInset(edge: .bottom) {
                if library.phase == .opening {
                    banner("Opening your Snapchat memories", share: library.openedShare)
                } else if let share = library.joinedShare {
                    banner("Joining split videos", share: share)
                }
            }
            .onChange(of: library.phase) { stopSelecting() }
            .navigationTitle(isSelecting ? Text("\(selection.count) selected") : Text("Album"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .alert("Delete \(selection.count) memories?", isPresented: $asksToRemove) {
                Button("Delete", role: .destructive, action: removeSelected)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("They are not saved. You can put them back from Removed under Swipe.")
            }
            .sheet(isPresented: $showsImports) { ImportsView() }
            .navigationDestination(isPresented: $showsRemoved) { RemovedView() }
            .fullScreenCover(item: $opened) { ViewerView(memories: library.album, start: $0) }
            .sheet(isPresented: $showsSave) { SaveView(selected: selectedMemories) }
        }
    }

    private func banner(_ title: LocalizedStringKey, share: Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.footnote.bold())
            ProgressView(value: share).tint(.brand)
        }
        .padding(14)
        .background(.regularMaterial, in: .rect(cornerRadius: 16))
        .padding(12)
    }

    private func stopSelecting() {
        isSelecting = false
        selection = []
    }

    private func removeSelected() {
        library.remove(selection)
        stopSelecting()
    }

    private var selectedMemories: [Memory]? {
        isSelecting ? library.album.filter { selection.contains($0.id) } : nil
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 2, pinnedViews: .sectionHeaders) {
                ForEach(library.sections) { section in
                    Section {
                        ForEach(section.memories) { memory in cell(memory) }
                    } header: {
                        Text(section.id, format: .dateTime.month(.wide).year())
                            .font(.headline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(.background.opacity(0.94))
                    }
                }
            }
            .coordinateSpace(.named("grid"))
        }
        .gesture(DirectionalPan(axis: .horizontal, isEnabled: isSelecting) { pan in
            dragSelection.handle(pan, memories: library.album, selection: selection) { selection = $0 }
        })
        .sensoryFeedback(.selection, trigger: selection.count)
        .scrollIndicators(.hidden)
        .overlay {
            if library.album.isEmpty, library.phase != .opening { ContentUnavailableView("No photos here", systemImage: "photo") }
        }
        .onScrollGeometryChange(for: Double.self) { geometry in
            let distance = geometry.contentSize.height - geometry.visibleRect.height
            return distance > 0 ? min(max(geometry.visibleRect.minY / distance, 0), 1) : 0
        } action: { _, value in
            progress = value
        }
    }

    private func cell(_ memory: Memory) -> some View {
        Button {
            if isSelecting { selection.formSymmetricDifference([memory.id]) } else { opened = memory }
        } label: {
            Thumbnail(memory: memory)
                .aspectRatio(3 / 4, contentMode: .fit)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("grid")) } action: { frame in
                    dragSelection.frames[memory.id] = frame
                }
                .onDisappear { dragSelection.frames[memory.id] = nil }
                .overlay(alignment: .bottomTrailing) {
                    if isSelecting {
                        let isSelected = selection.contains(memory.id)
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.title2)
                            .foregroundStyle(isSelected ? .black : .white, isSelected ? Color.brand : .white)
                            .shadow(radius: 2)
                            .padding(6)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(memory.date, format: .dateTime.day().month(.wide).year().hour().minute()))
        .accessibilityAddTraits(isSelecting && selection.contains(memory.id) ? .isSelected : [])
        .accessibilityIdentifier("memory")
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            if isSelecting {
                Button("Cancel", action: stopSelecting)
            } else {
                Menu("More", systemImage: library.lacksZips ? "exclamationmark.triangle" : "ellipsis.circle") {
                    @Bindable var library = library
                    Picker("Sorting", selection: $library.newestFirst) {
                        Text("Newest first").tag(true)
                        Text("Oldest first").tag(false)
                    }
                    Button("Removed (\(library.removed.count))", systemImage: "trash") { showsRemoved = true }
                    Button("Imported ZIP files", systemImage: library.lacksZips ? "exclamationmark.triangle" : "doc.zipper") { showsImports = true }
                }
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            if isSelecting {
                Button("Delete", systemImage: "trash") { asksToRemove = true }
                    .disabled(selection.isEmpty)
            } else {
                Button("Select") { isSelecting = true }
            }
            Button("Save") { showsSave = true }
                .bold()
                .disabled(isSelecting ? selection.isEmpty : library.album.isEmpty && library.unsure.isEmpty)
        }
    }
}
