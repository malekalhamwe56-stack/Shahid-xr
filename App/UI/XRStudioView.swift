import ImagePlayground
import ShahidCore
import SwiftUI

struct XRStudioView: View {
    let app: AppState
    @Environment(\.supportsImagePlayground) private var supportsPlayground
    @State private var prompt = ""
    @State private var backdrop: URL?
    @State private var drawing = false

    var body: some View {
        @Bindable var spatial = app.spatial
        List {
            Section(tr("Cinemas", "الصالات")) {
                ForEach(app.spatial.environments) { environment in
                    Button {
                        app.spatial.select(environment.id)
                        app.player.stageMode = .room
                    } label: {
                        HStack {
                            RoundedRectangle(cornerRadius: 8)
                                .fill(LinearGradient(colors: [color(environment.top), color(environment.horizon),
                                                              color(environment.accent)],
                                                     startPoint: .top, endPoint: .bottom))
                                .frame(width: 54, height: 34)
                            Text(verbatim: environment.localizedName).lineLimit(2)
                            Spacer()
                            if environment.id == app.spatial.environment.id {
                                Image(systemName: "checkmark").foregroundStyle(Theme.accent)
                            }
                        }
                    }
                    .foregroundStyle(.primary)
                    .swipeActions {
                        if app.spatial.custom.contains(environment) {
                            Button(tr("Delete", "حذف"), role: .destructive) { app.spatial.delete(environment) }
                        }
                    }
                }
            }
            Section(tr("Describe your own", "صف صالتك")) {
                TextField(tr("A cinema on the ocean at sunset", "سينما على البحر وقت الغروب"), text: $prompt,
                          axis: .vertical)
                if supportsPlayground {
                    Button(tr("Draw a backdrop with Image Playground", "ارسم خلفية بـ Image Playground"),
                           systemImage: "apple.image.playground") { drawing = true }
                        .disabled(prompt.isEmpty)
                    if backdrop != nil {
                        Label(tr("Backdrop ready", "الخلفية جاهزة"), systemImage: "photo")
                    }
                }
                Button(tr("Build this cinema", "ابنِ هذه الصالة"), systemImage: "wand.and.stars") {
                    app.spatial.create(from: prompt, backdrop: backdrop)
                    app.player.stageMode = .room
                    prompt = ""
                    backdrop = nil
                }
                .disabled(prompt.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Section(tr("Seat and screen", "المقعد والشاشة")) {
                LabeledSlider(tr("Screen width (m)", "عرض الشاشة (م)"), value: $spatial.room.width, range: 3...20,
                              neutral: 8)
                LabeledSlider(tr("Distance (m)", "المسافة (م)"), value: $spatial.room.distance, range: 3...18,
                              neutral: 7)
                LabeledSlider(tr("Curve", "التقوّس"), value: $spatial.room.curvature, range: 0...1, neutral: 0.3)
                LabeledSlider(tr("Height (m)", "الارتفاع (م)"), value: $spatial.room.height, range: -1...3)
                LabeledSlider(tr("Floor reflection", "انعكاس الأرض"), value: $spatial.room.reflection, range: 0...1,
                              neutral: 0.35)
                Toggle(tr("Seats", "المقاعد"), isOn: $spatial.room.showSeats)
                LabeledSlider(tr("Film light on the room", "إضاءة الفيلم على الصالة"), value: $spatial.roomLight,
                              range: 0...1, neutral: 0.25)
                LabeledSlider(tr("Ambient sound", "صوت المحيط"), value: $spatial.ambientVolume, range: 0...1)
            }
            Section(tr("Flat screen", "الشاشة العادية")) {
                LabeledSlider(tr("Glow around the picture", "توهج حول الصورة"), value: $spatial.ambientGlow,
                              range: 0...1)
            }
        }
        .navigationTitle(tr("Virtual cinema", "السينما الافتراضية"))
        .imagePlaygroundSheet(isPresented: $drawing, concepts: [.text(prompt)]) { url in
            backdrop = url
        }
    }

    private func color(_ rgb: RGB) -> Color {
        Color(red: Double(rgb.r), green: Double(rgb.g), blue: Double(rgb.b))
    }
}
