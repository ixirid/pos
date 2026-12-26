import SwiftUI
import PhotosUI

struct ItemsView: View {
    @EnvironmentObject var store: Store
    @State private var search = ""
    @State private var editing: Item?
    @State private var scanning = false

    var body: some View {
        NavigationStack {
            List {
                if store.isManager {
                    NavigationLink { CategoriesView() } label: {
                        Label("Категории", systemImage: "folder.fill")
                    }
                }
                ForEach(store.db.items.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)
                    || $0.barcode.contains(search) || $0.sku.localizedCaseInsensitiveContains(search) }) { item in
                    Button { if store.isManager { editing = item } } label: {
                        HStack(spacing: 12) {
                            ItemArt(item: item).frame(width: 50, height: 50).clipShape(RoundedRectangle(cornerRadius: 12))
                            VStack(alignment: .leading) {
                                Text(item.name)
                                Text(item.trackStock ? "Остаток \(item.stock)" : item.barcode)
                                    .font(.caption)
                                    .foregroundStyle(item.trackStock && item.stock <= item.lowStock ? .red : .secondary)
                            }
                            Spacer()
                            Text(store.money(item.price)).foregroundStyle(.secondary)
                        }
                    }.buttonStyle(.plain)
                }
            }
            .navigationTitle("Товары")
            .searchable(text: $search)
            .toolbar {
                Button { scanning = true } label: { Image(systemName: "barcode.viewfinder") }
                if store.isManager { Button { editing = Item() } label: { Image(systemName: "plus") } }
            }
            .sheet(item: $editing) { ItemEditor(item: $0) }
            .sheet(isPresented: $scanning) {
                ScannerSheet(note: "") { code in scanning = false; search = code }
            }
        }
    }
}

struct ItemEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State var item: Item
    @State private var photo: PhotosPickerItem?
    @State private var camera = false
    @State private var scanning = false
    @State private var confirmDelete = false

    init(item: Item) { _item = State(initialValue: item) }

    private var exists: Bool { store.db.items.contains { $0.id == item.id } }
    private var duplicate: Item? { store.find(barcode: item.barcode).flatMap { $0.id == item.id ? nil : $0 } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ItemArt(item: item).frame(width: 140, height: 140)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .frame(maxWidth: .infinity)
                    PhotosPicker(selection: $photo, matching: .images) { Label("Выбрать из фото", systemImage: "photo") }
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button("Сфотографировать", systemImage: "camera") { camera = true }
                    }
                    if item.imageName != nil {
                        Button("Убрать картинку", role: .destructive) { item.imageName = nil }
                    }
                    ColorDots(selection: $item.color)
                }
                Section("Основное") {
                    TextField("Название", text: $item.name)
                    Picker("Категория", selection: $item.categoryID) {
                        Text("Без категории").tag(UUID?.none)
                        ForEach(store.db.categories) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                    DecimalField(title: "Цена", value: $item.price)
                    DecimalField(title: "Себестоимость", value: $item.cost)
                    Toggle("Облагается налогом", isOn: $item.taxable)
                    Toggle("Избранное", isOn: $item.favorite)
                }
                Section("Коды") {
                    TextField("Артикул", text: $item.sku)
                    HStack {
                        TextField("Штрих-код", text: $item.barcode).keyboardType(.asciiCapable)
                        Button { scanning = true } label: { Image(systemName: "barcode.viewfinder") }
                            .buttonStyle(.borderless)
                    }
                    if let duplicate { Text("Этот код уже у товара «\(duplicate.name)»").foregroundStyle(.red) }
                }
                Section("Склад") {
                    Toggle("Учитывать остаток", isOn: $item.trackStock)
                    if item.trackStock {
                        Stepper("Остаток: \(item.stock)", value: $item.stock, in: -9999...999999)
                        TextField("Остаток", value: $item.stock, format: .number).keyboardType(.numbersAndPunctuation)
                        Stepper("Мало, если ≤ \(item.lowStock)", value: $item.lowStock, in: 0...9999)
                    }
                }
                if exists {
                    Button("Удалить товар", role: .destructive) { confirmDelete = true }
                }
            }
            .navigationTitle(exists ? "Товар" : "Новый товар")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") { save() }
                        .disabled(item.name.trimmingCharacters(in: .whitespaces).isEmpty || duplicate != nil)
                }
            }
            .onChange(of: photo) { _, p in
                Task { @MainActor in
                    if let data = try? await p?.loadTransferable(type: Data.self) {
                        item.imageName = store.saveImage(data) ?? item.imageName
                    }
                }
            }
            .fullScreenCover(isPresented: $camera) {
                CameraPicker { data in item.imageName = store.saveImage(data) ?? item.imageName }.ignoresSafeArea()
            }
            .sheet(isPresented: $scanning) {
                ScannerSheet(note: "") { code in item.barcode = code; scanning = false }
            }
            .confirmationDialog("Удалить «\(item.name)»?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Удалить", role: .destructive) {
                    store.db.items.removeAll { $0.id == item.id }
                    dismiss()
                }
            }
        }
    }

    private func save() {
        if let i = store.db.items.firstIndex(where: { $0.id == item.id }) { store.db.items[i] = item }
        else { store.db.items.append(item) }
        dismiss()
    }
}

struct CategoriesView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        List {
            ForEach($store.db.categories) { $c in
                VStack {
                    TextField("Название", text: $c.name).font(.headline)
                    ColorDots(selection: $c.color).buttonStyle(.borderless)
                }
            }.onDelete { offsets in
                let ids = offsets.map { store.db.categories[$0].id }
                for i in store.db.items.indices where ids.contains(store.db.items[i].categoryID ?? UUID()) {
                    store.db.items[i].categoryID = nil
                }
                store.db.categories.remove(atOffsets: offsets)
            }
        }
        .navigationTitle("Категории")
        .toolbar { Button { store.db.categories.append(Category(name: "Новая")) } label: { Image(systemName: "plus") } }
    }
}

struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (Data) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ c: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }
        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let data = (info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.9) { parent.onImage(data) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}
