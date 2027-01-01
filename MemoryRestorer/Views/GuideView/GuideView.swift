import SwiftUI

struct GuideView: View {
    /// Starts with the short guide for those who have already saved their memories.
    @State var onlyNew = false

    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var step = 0
    @State private var newest: Date?
    @State private var showsSave = false

    private var lastStep: Int { onlyNew ? 2 : 6 }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Picker("What do you want to get?", selection: $onlyNew) {
                    Text("All memories").tag(false)
                    Text("Only new ones").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 24)
                TabView(selection: $step) {
                    if onlyNew { newPages } else { allPages }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                Text("Step \(step + 1) of \(lastStep + 1)").font(.subheadline).foregroundStyle(.secondary)
                Button(step == lastStep ? "Done" : "Next") {
                    if step == lastStep { dismiss() } else { withAnimation { step += 1 } }
                }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.horizontal, 24)
            }
            .padding(.bottom, 24)
            .onAppear { newest = library.newestInExport }
            .onChange(of: onlyNew) { step = 0 }
            .sheet(isPresented: $showsSave) { SaveView(selected: nil) }
            .navigationTitle("Get your files")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }

    @ViewBuilder
    private var allPages: some View {
        page(0, "Log in to Snapchat", "Open accounts.snapchat.com and log in with your usual account.") {
            symbol("person.crop.circle")
            accountLink
        }
        page(1, "Tap My Data", "It is on the page that opens when you have logged in. After that you can choose what to export.") {
            HStack {
                Text("My Data").font(.headline)
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .padding(16)
            .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 14))
        }
        page(2, "Turn on Memories", "It is the only one you need. Dates and places are included.") {
            switchRow("Export your Memories", isOn: true)
            switchRow("Export JSON files", isOn: false)
            switchRow("User information", isOn: false)
        }
        page(3, "Include every year", "Leave the date range off, check your email address and submit.") {
            switchRow("Export data from a specific date range?", isOn: false)
            Text("Submit")
                .font(.headline)
                .foregroundStyle(.white)
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .background(.blue, in: .capsule)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        page(4, "Wait for the email", "It can take hours or days. You can follow it on the same page, under Your exports.") {
            symbol("envelope.badge")
        }
        page(5, "Download every ZIP in Safari", "Go back to the same page and download them all. Do not unzip them. To keep them out of iCloud, first choose On My iPhone in Settings → Apps → Safari → Downloads.") {
            file("mydata.zip")
            file("mydata-2.zip")
            file("mydata-3.zip")
        }
        page(6, "Add them here", "Tap Add ZIP files and choose them all. The app can move them in and delete them from Files, so they are only stored once. If space is short, take a few at a time and begin with the one without a number at the end.") {
            symbol("checkmark.circle")
            Label("Do not delete or cancel anything at Snapchat until everything is saved and you have checked it.", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
    }

    @ViewBuilder
    private var newPages: some View {
        if library.hasZips {
            page(0, "Save and delete the old ones first", "Otherwise the dates can get mixed up. What is already in Photos is skipped when you save, and then the app asks if you want to delete the old ZIP files.") {
                Button("Save the old ones") { showsSave = true }.buttonStyle(SecondaryButtonStyle())
            }
        } else {
            page(0, "Ready for the new ones", "There are no old ZIP files in the app, so nothing can get mixed up.") {
                symbol("checkmark.circle")
            }
        }
        page(1, "Order only the new ones", "Log in, tap My Data and turn on Memories and the date range. End with today.") {
            switchRow("Export your Memories", isOn: true)
            switchRow("Export data from a specific date range?", isOn: true)
            if let newest {
                Text("Your newest memory in the last export is from \(newest.formatted(date: .long, time: .omitted)). Begin with that day.")
                    .font(.headline)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text("Begin with the day you exported last time.")
                    .font(.headline)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            accountLink
        }
        page(2, "Add the new ZIP files", "When the email comes, download them all in Safari and choose them here. The one without a number at the end must be included, since it holds the dates. What is already in Photos is skipped.") {
            file("mydata.zip")
            file("mydata-2.zip")
        }
    }

    @ViewBuilder
    private var accountLink: some View {
        if let url = URL(string: "https://accounts.snapchat.com") {
            Link("Open accounts.snapchat.com", destination: url).buttonStyle(SecondaryButtonStyle())
        }
    }

    private func page(_ tag: Int, _ title: LocalizedStringKey, _ text: LocalizedStringKey,
                      @ViewBuilder illustration: () -> some View) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(title).font(.largeTitle.bold())
                Text(text).font(.title3).foregroundStyle(.secondary)
                VStack(spacing: 12, content: illustration).padding(.top, 20)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
        .tag(tag)
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 80))
            .frame(maxWidth: .infinity, minHeight: 200)
            .accessibilityHidden(true)
    }

    private func switchRow(_ title: LocalizedStringKey, isOn: Bool) -> some View {
        Toggle(title, isOn: .constant(isOn))
            .tint(.green)
            .allowsHitTesting(false)
            .padding(16)
            .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 14))
            .opacity(isOn ? 1 : 0.6)
    }

    private func file(_ name: String) -> some View {
        Label { Text(verbatim: name) } icon: { Image(systemName: "doc.zipper") }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 14))
    }
}
