import SwiftUI

struct ManageCategoriesView: View {
    @EnvironmentObject var store: ShopStore
    @Environment(\.dismiss) private var dismiss

    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                Section("New category") {
                    HStack {
                        TextField("e.g. Weekend finds", text: $newName)
                            .textInputAutocapitalization(.words)
                            .onSubmit(add)
                        Button("Add", action: add)
                            .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                if store.customCategories.isEmpty {
                    Section {
                        Text("No categories yet. Create one to tag shops with labels like \"Vintage\", \"Under $20\", or \"Furniture\".")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section("Your categories") {
                        ForEach(store.customCategories) { category in
                            HStack {
                                Text(category.name)
                                Spacer()
                                Text("\(store.shopCount(for: category))")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .onDelete { indexSet in
                            let categories = indexSet.map { store.customCategories[$0] }
                            categories.forEach { store.deleteCategory($0) }
                        }
                    }
                }
            }
            .navigationTitle("Categories")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func add() {
        if store.addCategory(named: newName) != nil {
            newName = ""
        }
    }
}
