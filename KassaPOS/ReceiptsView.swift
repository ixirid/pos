import SwiftUI

struct ReceiptsView: View {
    @EnvironmentObject var store: Store
    @State private var search = ""

    private var days: [(Date, [Receipt])] {
        let list = store.db.receipts.filter {
            search.isEmpty || "\($0.number)".contains(search) || $0.customerName.localizedCaseInsensitiveContains(search)
        }
        return Dictionary(grouping: list) { Calendar.current.startOfDay(for: $0.date) }
            .sorted { $0.key > $1.key }.map { ($0.key, $0.value) }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(days, id: \.0) { day, receipts in
                    Section(day.formatted(date: .long, time: .omitted)) {
                        ForEach(receipts) { r in
                            NavigationLink { ReceiptDetail(receipt: r) } label: {
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(store.money(r.total)).bold().strikethrough(r.refunded)
                                        Text("№ \(r.number) · \(r.date.formatted(date: .omitted, time: .shortened)) · \(r.payment)")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if r.refunded { Text("Возврат").font(.caption.bold()).foregroundStyle(.red) }
                                }
                            }
                        }
                    }
                }
            }
            .overlay { if store.db.receipts.isEmpty { ContentUnavailableView("Чеков пока нет", systemImage: "doc.text") } }
            .navigationTitle("Чеки")
            .searchable(text: $search, prompt: "Номер или клиент")
        }
    }
}

struct ReceiptDetail: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var printer: PrinterManager
    let receipt: Receipt
    var justSold = false
    @State private var image: UIImage?
    @State private var shareURL: URL?
    @State private var confirm = false

    init(receipt: Receipt, justSold: Bool = false) {
        self.receipt = receipt
        self.justSold = justSold
    }

    private var live: Receipt { store.db.receipts.first { $0.id == receipt.id } ?? receipt }

    var body: some View {
        ScrollView {
            if justSold {
                Label(live.change > 0 ? "Сдача \(store.money(live.change))" : "Оплачено",
                      systemImage: "checkmark.circle.fill")
                    .font(.title2.bold()).foregroundStyle(.green).padding(.top)
            }
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
                    .frame(maxWidth: 320)
                    .padding(10).background(.white, in: RoundedRectangle(cornerRadius: 8))
                    .shadow(color: .black.opacity(0.15), radius: 12, y: 6)
                    .padding()
            }
            if !printer.status.isEmpty { Text(printer.status).font(.footnote).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity)
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Чек № \(receipt.number)")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) {
                Button { print() } label: { Label(printer.busy ? "Печатаю…" : "Печать", systemImage: "printer.fill") }
                    .buttonStyle(PrimaryButton()).disabled(printer.busy)
                HStack {
                    if let shareURL { ShareLink(item: shareURL) { Label("Отправить PDF", systemImage: "square.and.arrow.up") } }
                    Spacer()
                    if !justSold && !live.refunded && store.isManager {
                        Button("Возврат", role: .destructive) { confirm = true }
                    }
                }
            }.padding().background(.bar)
        }
        .onAppear {
            printer.status = ""
            refresh()
            if justSold && store.db.settings.printer.autoPrint { print() }
        }
        .confirmationDialog("Вернуть весь чек?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Оформить возврат", role: .destructive) { store.refund(receipt.id); refresh() }
        }
    }

    private func refresh() {
        let img = ReceiptImage.render(live, settings: store.db.settings, logo: store.image(store.db.settings.logoName))
        image = img
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("chek-\(receipt.number).pdf")
        if (try? ReceiptImage.pdf(img).write(to: url)) != nil { shareURL = url }
    }
    private func print() {
        if let image { printer.printImage(image, settings: store.db.settings.printer) }
    }
}

struct ReportsView: View {
    @EnvironmentObject var store: Store
    @State private var period = 0

    private var list: [Receipt] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let back = [0, 6, 29, 36500][period]
        let from = cal.date(byAdding: .day, value: -back, to: today) ?? today
        return store.db.receipts.filter { $0.date >= from && !$0.refunded }
    }

    var body: some View {
        let sales = list.reduce(Decimal(0)) { $0 + $1.total }
        let cost = list.flatMap(\.lines).reduce(Decimal(0)) { $0 + $1.cost * Decimal($1.qty) }
        let tax = list.reduce(Decimal(0)) { $0 + $1.tax }
        let items = group(list.flatMap(\.lines).map { ($0.name, $0.total) })
        return List {
            Picker("Период", selection: $period) {
                Text("Сегодня").tag(0); Text("7 дней").tag(1); Text("30 дней").tag(2); Text("Всё").tag(3)
            }.pickerStyle(.segmented)
            Section("Итоги") {
                LabeledContent("Выручка", value: store.money(sales))
                LabeledContent("Валовая прибыль", value: store.money(sales - tax - cost))
                LabeledContent("Чеков", value: "\(list.count)")
                LabeledContent("Средний чек", value: store.money(list.isEmpty ? 0 : (sales / Decimal(list.count)).rounded()))
            }
            block("По оплате", group(list.map { ($0.payment, $0.total) }))
            block("По сотрудникам", group(list.map { ($0.cashier, $0.total) }))
            block("Топ товаров (до скидок)", Array(items.prefix(20)))
        }.navigationTitle("Отчёты")
    }

    private func group(_ pairs: [(String, Decimal)]) -> [(String, Decimal)] {
        Dictionary(pairs, uniquingKeysWith: +).sorted { $0.value > $1.value }.map { ($0.key, $0.value) }
    }
    private func block(_ title: String, _ rows: [(String, Decimal)]) -> some View {
        Section(title) {
            ForEach(rows, id: \.0) { LabeledContent($0.0, value: store.money($0.1)) }
        }
    }
}
