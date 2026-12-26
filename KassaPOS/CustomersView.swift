import SwiftUI

struct CustomersView: View {
    @EnvironmentObject var store: Store
    @State private var editing: Customer?
    var body: some View {
        NavigationStack {
            CustomerList { editing = $0 }
                .navigationTitle("Клиенты")
                .toolbar { Button { editing = Customer() } label: { Image(systemName: "plus") } }
                .sheet(item: $editing) { CustomerEditor(customer: $0) }
        }
    }
}

struct CustomerList: View {
    @EnvironmentObject var store: Store
    let onTap: (Customer) -> Void
    @State private var search = ""
    var body: some View {
        List(store.db.customers.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || $0.phone.contains(search) }) { c in
            Button { onTap(c) } label: {
                HStack {
                    VStack(alignment: .leading) {
                        Text(c.name)
                        Text(c.phone).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("★ \(c.points.plain)").foregroundStyle(.tint)
                }
            }.buttonStyle(.plain)
        }
        .searchable(text: $search, prompt: "Имя или телефон")
    }
}

struct CustomerPicker: View {
    @Environment(\.dismiss) private var dismiss
    let onPick: (Customer) -> Void
    @State private var creating: Customer?

    init(onPick: @escaping (Customer) -> Void) { self.onPick = onPick }
    var body: some View {
        NavigationStack {
            CustomerList { onPick($0); dismiss() }
                .navigationTitle("Клиент")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                    ToolbarItem(placement: .primaryAction) { Button("Новый") { creating = Customer() } }
                }
                .sheet(item: $creating) { CustomerEditor(customer: $0) }
        }
    }
}

struct CustomerEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State var customer: Customer
    private var exists: Bool { store.db.customers.contains { $0.id == customer.id } }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Имя", text: $customer.name)
                TextField("Телефон", text: $customer.phone).keyboardType(.phonePad)
                TextField("Заметка", text: $customer.note)
                Section("Лояльность") {
                    if store.isManager { DecimalField(title: "Бонусы", value: $customer.points) }
                    else { LabeledContent("Бонусы", value: customer.points.plain) }
                    LabeledContent("Визитов", value: "\(customer.visits)")
                    LabeledContent("Потрачено", value: store.money(customer.spent))
                }
                if exists && store.isManager {
                    Button("Удалить клиента", role: .destructive) {
                        store.db.customers.removeAll { $0.id == customer.id }
                        if store.cart.customerID == customer.id { store.cart.customerID = nil }
                        dismiss()
                    }
                }
            }
            .navigationTitle(exists ? "Клиент" : "Новый клиент")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        if let i = store.db.customers.firstIndex(where: { $0.id == customer.id }) { store.db.customers[i] = customer }
                        else { store.db.customers.append(customer) }
                        dismiss()
                    }.disabled(customer.name.isEmpty)
                }
            }
        }
    }
}
