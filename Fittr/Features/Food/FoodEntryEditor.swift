import PhotosUI
import SwiftData
import SwiftUI

/// What to open the food editor on, and how.
struct FoodEditorRequest: Identifiable {
    enum Start {
        /// Straight to the camera: the plate is in front of you.
        case camera
        /// Keyboard up on the description, ready to type or dictate.
        case text
        case none
    }

    let id = UUID()
    /// `nil` logs something new.
    var entry: FoodEntry?
    var start: Start = .none
    /// When a new entry should default to, for logging against a past day.
    var eatenAt: Date?
}

/// Logs or edits one thing eaten: a photo, a description, or both, with the
/// time and a free note.
struct FoodEntryEditor: View {
    let request: FoodEditorRequest
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var draft: FoodLog.Draft
    @State private var preview: UIImage?
    @State private var pickedItem: PhotosPickerItem?
    @State private var showingCamera = false
    @State private var timeCameFromPhoto = false
    @State private var saveError: String?
    @State private var manualKcalText: String
    @FocusState private var summaryFocused: Bool

    init(request: FoodEditorRequest) {
        self.request = request
        var draft = FoodLog.Draft()
        if let eatenAt = request.eatenAt { draft.eatenAt = eatenAt }
        if let entry = request.entry {
            draft.eatenAt = entry.eatenAt
            draft.summary = entry.summary
            draft.notes = entry.notes
        }
        _draft = State(initialValue: draft)
        let manual = request.entry.flatMap { $0.estimateSource == .manual ? $0.estimatedKcal : nil }
        _manualKcalText = State(initialValue: manual.map { String(Int($0)) } ?? "")
    }

    private var entry: FoodEntry? { request.entry }
    private var cameraAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }
    private var hasPhoto: Bool { preview != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What did you eat or drink?", text: $draft.summary, axis: .vertical)
                        .lineLimit(2...6)
                        .focused($summaryFocused)
                        .accessibilityIdentifier("food.summary")
                } footer: {
                    Text("To dictate, tap the microphone on the keyboard.")
                }

                Section("Photo") {
                    if let preview {
                        Image(uiImage: preview)
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity)
                            .frame(height: 220)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                            .accessibilityLabel("Photo of the food")
                    }
                    if cameraAvailable {
                        Button {
                            showingCamera = true
                        } label: {
                            Label(hasPhoto ? "Retake photo" : "Take photo", systemImage: "camera")
                        }
                    }
                    PhotosPicker(selection: $pickedItem, matching: .images) {
                        Label("Choose from library", systemImage: "photo.on.rectangle")
                    }
                    if hasPhoto {
                        Button(role: .destructive) {
                            removePhoto()
                        } label: {
                            Label("Remove photo", systemImage: "trash")
                        }
                    }
                }

                Section {
                    DatePicker("Time", selection: $draft.eatenAt, in: ...Date.now)
                        .accessibilityIdentifier("food.time")
                } footer: {
                    if timeCameFromPhoto {
                        Text("Set to when the photo was taken.")
                    }
                }

                Section("Notes") {
                    TextField("Portion, context, anything worth knowing", text: $draft.notes, axis: .vertical)
                        .lineLimit(2...6)
                        .accessibilityIdentifier("food.notes")
                }

                Section {
                    if let entry, entry.estimateSource == .claude, let estimate = EnergyFormatting.entryKcal(entry) {
                        LabeledContent("Claude's estimate", value: estimate)
                        if !entry.estimateBasis.isEmpty {
                            Text(entry.estimateBasis)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    TextField("Your own figure, in kcal", text: $manualKcalText)
                        .keyboardType(.numberPad)
                        .accessibilityIdentifier("food.kcal")
                } header: {
                    Text("Calories")
                } footer: {
                    Text("Leave empty to have Claude estimate from the photo and description. A figure typed here is kept as it is.")
                }

                if let saveError {
                    Text(saveError).foregroundStyle(FittrTheme.danger)
                }
            }
            .navigationTitle(entry == nil ? "Log food" : "Edit entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!FoodLog.isWorthSaving(draft, existingPhoto: entry?.photoFileName != nil))
                        .accessibilityIdentifier("food.save")
                }
            }
            .fullScreenCover(isPresented: $showingCamera) {
                CameraPicker { image in
                    if let image { setPhoto(image) }
                    showingCamera = false
                }
                .ignoresSafeArea()
            }
            .onChange(of: pickedItem) { _, item in
                guard let item else { return }
                Task { await loadPicked(item) }
            }
            .task { await prepare() }
        }
    }

    private func prepare() async {
        if let fileName = entry?.photoFileName, preview == nil {
            preview = await FoodPhotoStore.shared.thumbnail(for: fileName, maxPixelSide: 1200)
        }
        switch request.start {
        case .camera where cameraAvailable:
            // Let the sheet finish arriving; a cover presented mid-transition is dropped.
            try? await Task.sleep(for: .milliseconds(500))
            showingCamera = true
        case .text:
            summaryFocused = true
        default:
            break
        }
    }

    private func loadPicked(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
            saveError = "That photo couldn't be loaded."
            return
        }
        setPhoto(image)
        // Only a new entry follows the photo's clock; an existing one keeps
        // the time it was given.
        if entry == nil, let taken = FoodPhotoStore.captureDate(ofImageData: data), taken <= .now {
            draft.eatenAt = taken
            timeCameFromPhoto = true
        }
    }

    private func setPhoto(_ image: UIImage) {
        guard let jpeg = FoodPhotoStore.jpegForStorage(image) else { return }
        draft.newPhotoJPEG = jpeg
        draft.removePhoto = false
        preview = UIImage(data: jpeg)
        saveError = nil
    }

    private func removePhoto() {
        draft.newPhotoJPEG = nil
        draft.removePhoto = true
        preview = nil
        pickedItem = nil
        timeCameFromPhoto = false
    }

    private func save() {
        do {
            var draft = draft
            draft.manualKcal = Double(manualKcalText).flatMap { $0 >= 0 ? $0 : nil }
            let saved: FoodEntry
            if let entry {
                try FoodLog.update(entry, with: draft, in: modelContext)
                saved = entry
            } else {
                saved = try FoodLog.add(draft, in: modelContext)
            }
            // Runs on after the sheet has gone; the figure appears when it lands.
            let context = modelContext
            Task { await FittrDependencies.shared.foodEstimation.estimate(saved, in: context) }
            dismiss()
        } catch {
            saveError = "Couldn't save: \(error.localizedDescription)"
        }
    }
}

/// The system camera. Hands back the shot, or `nil` when cancelled.
private struct CameraPicker: UIViewControllerRepresentable {
    let onFinish: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onFinish: (UIImage?) -> Void

        init(onFinish: @escaping (UIImage?) -> Void) {
            self.onFinish = onFinish
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            onFinish(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onFinish(nil)
        }
    }
}
