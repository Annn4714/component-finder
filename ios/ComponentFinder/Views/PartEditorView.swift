import SwiftUI

struct PartEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: PartStore

    let part: Part?
    let onSave: (Part) -> Void

    @State private var name = ""
    @State private var spec = ""
    @State private var note = ""
    @State private var slotNumber = 1
    @State private var qty = 0

    private var isNew: Bool { part == nil }

    var body: some View {
        NavigationStack {
            Form {
                Section("元件信息") {
                    TextField("名称（必填）", text: $name)
                    TextField("规格 / 参数", text: $spec)
                    TextField("备注", text: $note)
                }

                Section("存放") {
                    Stepper("格子号：\(slotNumber)", value: $slotNumber, in: 1...max(1, store.slotsTotal))
                    Stepper("数量：\(qty)", value: $qty, in: 0...99999)
                }
            }
            .navigationTitle(isNew ? "新增元件" : "编辑元件")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear(perform: prefill)
        }
    }

    private func prefill() {
        guard let part else { return }
        name = part.name
        spec = part.spec
        note = part.note
        slotNumber = part.slotNumber
        qty = part.qty
    }

    private func save() {
        let result = Part(
            id: part?.id ?? "",
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            spec: spec.trimmingCharacters(in: .whitespacesAndNewlines),
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            slot: slotNumber - 1,
            qty: qty
        )
        onSave(result)
        dismiss()
    }
}
