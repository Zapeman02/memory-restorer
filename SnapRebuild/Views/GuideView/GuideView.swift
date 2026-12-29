import SwiftUI

struct GuideView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var step = 0

    private static let lastStep = 6

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                TabView(selection: $step) {
                    page(0, "Log in to Snapchat", "Open accounts.snapchat.com and log in with your usual account.") {
                        symbol("person.crop.circle")
                        if let url = URL(string: "https://accounts.snapchat.com") {
                            Link("Open accounts.snapchat.com", destination: url).buttonStyle(SecondaryButtonStyle())
                        }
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
                    page(5, "Download everything here", "Tap Download from Snapchat on the first page, log in, open My Data and tap Download all. You can leave the app meanwhile.") {
                        file("mydata.zip")
                        file("mydata-2.zip")
                        file("mydata-3.zip")
                    }
                    page(6, "Or add the ZIPs yourself", "If you downloaded them somewhere else, save them in Files without unzipping them. Begin with the one without a number at the end if you take one at a time.") {
                        symbol("checkmark.circle")
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                Text("Step \(step + 1) of \(Self.lastStep + 1)").font(.subheadline).foregroundStyle(.secondary)
                Button(step == Self.lastStep ? "Done" : "Next") {
                    if step == Self.lastStep { dismiss() } else { withAnimation { step += 1 } }
                }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.horizontal, 24)
            }
            .padding(.bottom, 24)
            .navigationTitle("Get your files")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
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
