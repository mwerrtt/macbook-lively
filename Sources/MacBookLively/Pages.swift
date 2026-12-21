import LivelyCore
import SwiftUI

private extension View {
    /// Section footers read as plain left-aligned text, also over several lines.
    func footnote() -> some View {
        foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: YouTube

private func time(_ seconds: Double) -> String {
    Duration.seconds(seconds.rounded()).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
}

/// The resolutions a video is offered in, with what each one downloads.
private struct YouTubeQualityPicker: View {
    let info: YouTubeInfo
    /// Length of the wanted part, nil for the whole video.
    let clip: Double?
    @Binding var resolution: Int

    var body: some View {
        Picker(L("Quality", "Kalite"), selection: Binding(get: { info.option(closestTo: resolution)?.resolution ?? 0 }, set: { resolution = $0 })) {
            ForEach(info.options) { option in
                let seconds = option.stream == nil ? info.duration : clip ?? info.duration
                let size = option.approximateBytes(of: seconds, in: info.duration)?.formatted(.byteCount(style: .file))
                Text([option.name, size].compactMap { $0 }.joined(separator: "  ·  ")).tag(option.resolution)
            }
        }
    }
}

struct YouTubeSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("youtubeHeight") private var resolution = 1440
    @State private var text = ""
    @State private var info: YouTubeInfo?
    @State private var error: String?
    @State private var lookup: Task<Void, Never>?
    @State private var clips = false
    @State private var start = 0.0
    @State private var length = 60.0

    private var link: YouTubeLink? { YouTubeLink(text) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L("Add from YouTube", "YouTube'dan ekle")).font(.title2.weight(.semibold))
                Text(L("Paste a link to a video or a Short. Only the picture is downloaded, never the sound.", "Bir video ya da Shorts bağlantısı yapıştır. Yalnızca görüntü indirilir, ses indirilmez."))
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                TextField("https://www.youtube.com/watch?v=…", text: $text).textFieldStyle(.roundedBorder).onSubmit(find)
                    .onChange(of: text) { info = nil; error = nil }
                Button(L("Find", "Bul"), action: find).disabled(link == nil || lookup != nil)
            }
            if lookup != nil {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(DownloaderTools(folder: model.files.tools).isInstalled
                        ? L("Looking up the video…", "Video aranıyor…")
                        : L("Getting the YouTube helper, about 80 MB, first time only…", "YouTube yardımcısı indiriliyor, yaklaşık 80 MB, yalnızca ilk seferde…"))
                }
                .foregroundStyle(.secondary)
            } else if let error {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            } else if let info {
                details(info)
            }
            Text(L("Only add videos you have the right to use.", "Yalnızca kullanma hakkın olan videoları ekle.")).font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button(L("Cancel", "Vazgeç"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Add to library", "Kütüphaneye ekle"), action: add)
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(info == nil || lookup != nil)
            }
        }
        .padding(24)
        .frame(width: 520)
        .onAppear {
            if let copied = NSPasteboard.general.string(forType: .string), YouTubeLink(copied) != nil { text = copied }
        }
        .onDisappear { lookup?.cancel() }
    }

    private func details(_ info: YouTubeInfo) -> some View {
        let chosen = info.option(closestTo: resolution)
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(info.title).font(.headline).lineLimit(2)
                Text([info.channel, time(info.duration), chosen.map { "\($0.width) × \($0.height)" } ?? ""].filter { !$0.isEmpty }.joined(separator: "  ·  "))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            // The remembered choice stays as it is when this video doesn't offer it.
            YouTubeQualityPicker(info: info, clip: clips && info.duration > 10 ? length : nil, resolution: $resolution)
            if info.duration > 10 {
                Toggle(L("Keep only a part", "Yalnızca bir bölümünü al"), isOn: $clips)
                if clips {
                    LabeledContent(L("Start", "Başlangıç")) {
                        Slider(value: $start, in: 0...max(info.duration - 5, 1))
                        Text(time(start)).monospacedDigit().frame(width: 60, alignment: .trailing)
                    }
                    Picker(L("Length", "Uzunluk"), selection: $length) {
                        ForEach([15.0, 30, 60, 180, 600], id: \.self) { Text(time($0)).tag($0) }
                    }
                    Text(chosen?.stream == nil
                        ? L("This video can only be downloaded whole; the rest is removed afterwards.", "Bu video yalnızca bütün olarak indirilebiliyor; kalanı sonra silinir.")
                        : L("Only this part is downloaded.", "Yalnızca bu bölüm indirilir.")).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }

    private func find() {
        guard let link else { return }
        lookup?.cancel()
        info = nil
        error = nil
        lookup = Task {
            do {
                let found = try await model.youtube.info(link)
                guard !Task.isCancelled else { return }
                info = found
                start = 0
                clips = found.duration > 600
            } catch {
                guard !Task.isCancelled else { return }
                self.error = error.localizedDescription
            }
            lookup = nil
        }
    }

    private func add() {
        guard let link, let info, let option = info.option(closestTo: resolution) else { return }
        let range = clips && info.duration > 10 ? start...min(start + length, info.duration) : nil
        model.importYouTube(link, title: info.title, option, clip: range)
        dismiss()
    }
}

// MARK: Changing the quality

struct QualitySheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let wallpaper: Wallpaper
    @State private var resolution = 0
    @State private var info: YouTubeInfo?
    @State private var error: String?
    @State private var start = 0.0

    private var link: YouTubeLink? {
        if case .youtube(let address) = wallpaper.source { YouTubeLink(address) } else { nil }
    }
    private var smaller: [Int] { VideoQuality.resolutions.filter { $0 > 0 && $0 < min(wallpaper.width, wallpaper.height) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L("Change quality", "Kaliteyi değiştir")).font(.title2.weight(.semibold))
                Text(wallpaper.title).lineLimit(2)
                Text(L("Now: ", "Şu an: ") + [wallpaper.resolutionLabel, "\(wallpaper.width) × \(wallpaper.height)", wallpaper.byteCount.formatted(.byteCount(style: .file))].joined(separator: "  ·  "))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if link != nil { youtube } else { file }
            Text(L("The current video moves to the Trash once the new one is ready.", "Yeni video hazır olunca şimdiki Çöp Sepeti'ne taşınır."))
                .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(L("Cancel", "Vazgeç"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Change", "Değiştir"), action: change).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(!canChange)
            }
        }
        .padding(24)
        .frame(width: 520)
        .onAppear { resolution = link == nil ? smaller.first ?? 0 : min(wallpaper.width, wallpaper.height) }
        .task {
            guard let link else { return }
            do { info = try await model.youtube.info(link) } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }

    @ViewBuilder private var youtube: some View {
        if let info {
            let part = wallpaper.part(ofVideoLasting: info.duration)
            YouTubeQualityPicker(info: info, clip: part == .whole ? nil : wallpaper.duration, resolution: $resolution)
            if part == .unknown {
                LabeledContent(L("Start", "Başlangıç")) {
                    Slider(value: $start, in: 0...max(info.duration - wallpaper.duration, 1))
                    Text(time(start)).monospacedDigit().frame(width: 60, alignment: .trailing)
                }
                Text(L("This part was added before the app remembered where it starts. Set its start in the full video.", "Bu bölüm, uygulama başlangıç yerini kaydetmeye başlamadan önce eklenmiş. Videonun neresinden başladığını seç."))
                    .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        } else if let error {
            Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
        } else {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(L("Looking up the video…", "Video aranıyor…"))
            }
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var file: some View {
        if smaller.isEmpty {
            Text(L("This video is already as small as it gets.", "Bu video zaten en küçük çözünürlükte."))
        } else {
            Picker(L("Quality", "Kalite"), selection: $resolution) { ForEach(smaller, id: \.self) { Text(YouTubeOption.name($0)).tag($0) } }
            Text(L("Added files can only be made smaller. For more detail, add the original file again.", "Dosyadan eklenen videolar yalnızca küçültülebilir. Daha fazla ayrıntı için asıl dosyayı yeniden ekle."))
                .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var canChange: Bool {
        guard link != nil else { return smaller.contains(resolution) }
        guard let option = info?.option(closestTo: resolution) else { return false }
        return option.width != wallpaper.width || option.height != wallpaper.height
    }

    private func change() {
        if let link {
            guard let info, let option = info.option(closestTo: resolution) else { return }
            let from: Double? = switch wallpaper.part(ofVideoLasting: info.duration) {
            case .whole: nil
            case .from(let known): known
            case .unknown: start
            }
            model.changeQuality(of: wallpaper, link, option, clip: from.map { $0...$0 + wallpaper.duration })
        } else {
            model.changeQuality(of: wallpaper, to: resolution)
        }
        dismiss()
    }
}

// MARK: Displays

struct DisplaysPage: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Section {
                ForEach(model.displays) { display in
                    let chosen = model.wallpaper(model.assignments.wallpaper(for: display.id))
                    HStack(spacing: 16) {
                        Group {
                            if let chosen { Thumbnail(url: model.thumbnailURL(chosen)) } else { Rectangle().fill(.quaternary) }
                        }
                        .frame(width: 144, height: 81).clipShape(RoundedRectangle(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(display.name).font(.headline)
                            Text(chosen == nil ? L("Off", "Kapalı") : model.pauseReasons[display.id]?.label ?? L("Playing", "Oynuyor")).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Picker("", selection: Binding(
                            get: { model.assignments.perDisplay[display.id] },
                            set: { id in model.apply(model.wallpaper(id), to: display) }
                        )) {
                            Text(L("Same as all displays", "Tüm ekranlarla aynı")).tag(UUID?.none)
                            ForEach(model.wallpapers) { Text($0.title).tag(UUID?.some($0.id)) }
                        }
                        .labelsHidden().frame(width: 220)
                    }
                    .padding(.vertical, 4)
                }
            } header: { Text(L("Displays", "Ekranlar")) } footer: {
                Text(L("Displays that share a wallpaper also share the work, so a second display costs almost nothing extra.", "Aynı duvar kağıdını gösteren ekranlar işi de paylaşır, bu yüzden ikinci ekranın ek yükü çok azdır.")).footnote()
            }
            Section(L("Picture", "Görüntü")) {
                Toggle(L("Fill the screen (crops the edges if needed)", "Ekranı doldur (gerekirse kenarları kırpar)"), isOn: $model.fillScreen)
                Picker(L("Speed", "Hız"), selection: $model.speed) {
                    ForEach([0.5, 0.75, 1, 1.25, 1.5], id: \.self) { Text("\($0.formatted())×").tag($0) }
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: Lock screen

struct LockScreenPage: View {
    @EnvironmentObject private var model: AppModel
    @State private var choice: UUID?

    var body: some View {
        Form {
            Section {
                let shown = model.wallpaper(choice)
                ZStack {
                    if let shown { Thumbnail(url: model.thumbnailURL(shown)) } else { Rectangle().fill(.quaternary) }
                    VStack(spacing: 0) {
                        Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide)).font(.headline)
                        Text(Date.now, format: .dateTime.hour().minute()).font(.system(size: 64, weight: .semibold, design: .rounded))
                        Spacer()
                    }
                    .foregroundStyle(.white.opacity(0.92)).shadow(radius: 8).padding(.top, 26)
                }
                .frame(width: 440, height: 275).clipShape(RoundedRectangle(cornerRadius: 16)).frame(maxWidth: .infinity).padding(.vertical, 8)
                Picker(L("Wallpaper", "Duvar kağıdı"), selection: $choice) {
                    ForEach(model.wallpapers) { Text($0.title).tag(UUID?.some($0.id)) }
                }
                HStack {
                    Label(status.text, systemImage: status.symbol).foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                    if case .on = model.lockStatus { Button(L("Restore previous", "Öncekini geri yükle")) { model.restoreLockScreen() } }
                    Button(L("Use on lock screen", "Kilit ekranında kullan")) { if let shown { model.useOnLockScreen(shown) } }
                        .buttonStyle(.borderedProminent).disabled(shown == nil || model.isUpdatingLockScreen)
                }
            } footer: {
                Text(L("macOS only lets its own wallpapers move on the lock screen, so MacBook Lively adds your video to the system's list and selects it. This replaces your current macOS wallpaper on every desktop; you can restore it here at any time.",
                       "macOS kilit ekranında yalnızca kendi duvar kağıtlarının hareket etmesine izin verir. Bu yüzden MacBook Lively videonu sistemin listesine ekleyip seçer. Bu işlem tüm masaüstlerindeki mevcut macOS duvar kağıdının yerine geçer; istediğin zaman buradan geri yükleyebilirsin."))
                    .footnote()
            }
        }
        .formStyle(.grouped)
        .task(id: model.wallpapers.isEmpty) {
            model.refreshLockStatus()
            if case .on(let id) = model.lockStatus { choice = id } else { choice = model.current?.id ?? model.wallpapers.first?.id }
        }
    }

    private var status: (text: String, symbol: String) {
        if model.isUpdatingLockScreen { return (L("Preparing…", "Hazırlanıyor…"), "hourglass") }
        switch model.lockStatus {
        case .unsupported: return (L("Not ready on this Mac yet", "Bu Mac'te henüz hazır değil"), "exclamationmark.triangle")
        case .off: return (L("Off", "Kapalı"), "lock.open")
        case .on(let id): return (L("On: ", "Açık: ") + (model.wallpaper(id)?.title ?? ""), "lock.fill")
        }
    }
}

// MARK: Settings

struct SettingsPage: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Section {
                Picker(L("When I use other apps", "Başka uygulama kullanırken"), selection: $model.coverRule) {
                    Text(L("Pause if a window covers the desktop", "Bir pencere masaüstünü kaplarsa durdur")).tag(CoverRule.covered)
                    Text(L("Always pause", "Her zaman durdur")).tag(CoverRule.anyApp)
                    Text(L("Keep playing", "Oynatmaya devam et")).tag(CoverRule.never)
                }
                Toggle(L("Pause on battery", "Pildeyken durdur"), isOn: $model.pauseOnBattery)
                Toggle(L("Pause in Low Power Mode", "Düşük Güç Modu'nda durdur"), isOn: $model.pauseInLowPower)
                Toggle(L("Pause when the Mac gets hot", "Mac ısındığında durdur"), isOn: $model.pauseWhenHot)
            } header: { Text(L("Save power", "Tasarruf")) } footer: {
                Text(L("The wallpaper always pauses while the display is locked or asleep.", "Ekran kilitliyken ya da uykudayken duvar kağıdı her zaman durur.")).footnote()
            }
            Section {
                Picker(L("Quality of added files", "Eklenen dosyaların kalitesi"), selection: $model.fileResolution) {
                    ForEach(VideoQuality.resolutions, id: \.self) { Text($0 == 0 ? L("Original", "Orijinal") : YouTubeOption.name($0)).tag($0) }
                }
                Toggle(L("At most 30 frames per second", "Saniyede en fazla 30 kare"), isOn: $model.fileLimits30)
            } header: { Text(L("Adding videos", "Video ekleme")) } footer: {
                Text(L("Larger files are converted once when you add them, so they need less power every time they play. Smaller ones stay as they are. For YouTube videos, you pick the quality when you add them. To change a video that is already in the library, right-click it.", "Seçtiğinden büyük dosyalar eklenirken bir kez dönüştürülür; böylece her oynatmada daha az güç harcanır. Küçükler olduğu gibi kalır. YouTube videolarında kaliteyi eklerken seçersin. Kütüphanedeki bir videoyu değiştirmek için ona sağ tıkla.")).footnote()
            }
            Section(L("General", "Genel")) {
                Picker(selection: $model.language) {
                    ForEach(AppLanguage.allCases) { Text($0.label).tag($0) }
                } label: {
                    Label(AppLanguage.current.isTurkish ? "Dil (Language)" : "Language", systemImage: "globe")
                }
                Toggle(L("Open at login", "Oturum açılınca başlat"), isOn: Binding(get: { model.launchesAtLogin }, set: { model.launchesAtLogin = $0 }))
                LabeledContent(L("YouTube helper", "YouTube yardımcısı")) { Button(L("Update now", "Şimdi güncelle")) { model.updateYouTubeHelper() } }
                LabeledContent(L("Library folder", "Kütüphane klasörü")) { Button(L("Show in Finder", "Finder'da göster")) { NSWorkspace.shared.open(model.files.root) } }
            }
        }
        .formStyle(.grouped)
    }
}
