import SwiftUI
import PhotosUI
import VisionKit

/// Kayıt ekranındaki fiş satırı: fiş yoksa ekleme menüsü (belge tarama /
/// fotoğraflardan seçme), varsa küçük önizleme, büyütme ve kaldırma.
///
/// Seçilen görüntü küçültülüp `imageData`'ya yazılır; ardından `onImage` ile
/// metin tanıma için üst ekrana verilir (tutar, tarih, mağaza adı).
struct ReceiptRow: View {

    /// Satırdaki metinler: işlemlerde "Fiş", planlı ödemelerde "Fotoğraf".
    struct Titles {
        let add: LocalizedStringKey
        let added: LocalizedStringKey
        let scan: LocalizedStringKey
        let reading: LocalizedStringKey
        let show: LocalizedStringKey
        let remove: LocalizedStringKey

        static let receipt = Titles(
            add: "Fiş ekle", added: "Fiş eklendi", scan: "Fişi tara",
            reading: "Fiş okunuyor…", show: "Fişi göster", remove: "Fişi kaldır"
        )
        static let document = Titles(
            add: "Fotoğraf ekle", added: "Fotoğraf eklendi", scan: "Belgeyi tara",
            reading: "Belge okunuyor…", show: "Fotoğrafı göster", remove: "Fotoğrafı kaldır"
        )
    }

    @Binding var imageData: Data?
    var titles: Titles = .receipt
    let onImage: (UIImage) async -> Void

    @State private var pickerItem: PhotosPickerItem?
    @State private var isPhotoPickerPresented = false
    @State private var isScannerPresented = false
    @State private var isViewerPresented = false
    @State private var isReading = false

    var body: some View {
        Group {
            if let imageData, let image = UIImage(data: imageData) {
                HStack(spacing: 12) {
                    Button {
                        isViewerPresented = true
                    } label: {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 40, height: 40)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(titles.show)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(titles.added)
                            .font(.subheadline)
                        if isReading {
                            Label(titles.reading, systemImage: "text.viewfinder")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button(role: .destructive) {
                        self.imageData = nil
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(AppTheme.expense)
                    .accessibilityLabel(titles.remove)
                }
            } else {
                Menu {
                    if VNDocumentCameraViewController.isSupported {
                        Button {
                            isScannerPresented = true
                        } label: {
                            Label(titles.scan, systemImage: "doc.viewfinder")
                        }
                    }
                    Button {
                        isPhotoPickerPresented = true
                    } label: {
                        Label("Fotoğraflardan seç", systemImage: "photo.on.rectangle")
                    }
                } label: {
                    Label(titles.add, systemImage: "paperclip")
                }
            }
        }
        .photosPicker(isPresented: $isPhotoPickerPresented, selection: $pickerItem, matching: .images)
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    await use(image)
                }
                pickerItem = nil
            }
        }
        .fullScreenCover(isPresented: $isScannerPresented) {
            DocumentScannerView { image in
                isScannerPresented = false
                if let image { Task { await use(image) } }
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $isViewerPresented) {
            if let imageData, let image = UIImage(data: imageData) {
                ReceiptViewer(image: image)
            }
        }
    }

    private func use(_ image: UIImage) async {
        guard let data = ReceiptScanner.compressedJPEG(from: image),
              let compressed = UIImage(data: data) else { return }
        imageData = data
        isReading = true
        await onImage(compressed)
        isReading = false
    }
}

/// Fişin tam ekran görünümü (yakınlaştırılabilir).
struct ReceiptViewer: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView([.horizontal, .vertical]) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .containerRelativeFrame(.horizontal)
            }
            .background(Color.black)
            .navigationTitle("Fiş")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kapat") { dismiss() }
                }
            }
        }
    }
}

/// VisionKit belge tarayıcı: kenarları bulur, perspektifi düzeltir.
/// İlk sayfa döner; vazgeçilirse `nil`.
struct DocumentScannerView: UIViewControllerRepresentable {
    let onFinish: (UIImage?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onFinish: (UIImage?) -> Void

        init(onFinish: @escaping (UIImage?) -> Void) {
            self.onFinish = onFinish
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            onFinish(scan.pageCount > 0 ? scan.imageOfPage(at: 0) : nil)
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            onFinish(nil)
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            onFinish(nil)
        }
    }
}
