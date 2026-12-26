import Foundation

/// Una persona que te debe parte de un gasto, mientras se edita el formulario.
struct ShareDraft: Identifiable {
    enum Amount: Hashable, Sendable {
        /// Una parte del total: 1 = 100%, 2 = 50%, 3 = 33% (un tercio exacto), 4 = 25%. Sigue al total.
        case part(Int)
        /// Lo que escribió el usuario. No cambia con el total.
        case typed(String)
    }

    /// Opciones rápidas: divisor y etiqueta.
    static let presets: [(divisor: Int, label: String)] = [(1, "100%"), (2, "50%"), (3, "33%"), (4, "25%")]

    let id: UUID
    var name = ""
    var amount: Amount
    /// Nadie eligió el monto: se reparte en partes iguales al agregar o quitar personas.
    var isAutomatic: Bool
    /// Compartido ya guardado (al editar): conserva su id, su estado de pago y sus centavos exactos.
    let original: Debt?

    init(part divisor: Int) {
        id = UUID()
        amount = .part(divisor)
        isAutomatic = true
        original = nil
    }

    init(_ debt: Debt, currency: String) {
        id = debt.id
        name = debt.counterpartyName
        amount = .typed(CurrencyFormatter.inputString(fromCents: debt.amountCents, currency: currency))
        isAutomatic = false
        original = debt
    }

    var isSettled: Bool { original?.isSettled == true }
    var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }

    func cents(total: Int?, currency: String) -> Int? {
        switch amount {
        case .part(let divisor):
            // Hacia abajo: varias partes nunca suman más que el total.
            return total.map { CurrencyFormatter.roundedDownToInputable($0 / divisor, currency: currency) }
        case .typed(let text):
            if let original, text == CurrencyFormatter.inputString(fromCents: original.amountCents, currency: currency) {
                return original.amountCents
            }
            return CurrencyFormatter.cents(fromInput: text, currency: currency)
        }
    }

    func debt(cents: Int, direction: DebtDirection) -> Debt {
        var debt = original ?? Debt(id: id, counterpartyName: "", amountCents: cents, direction: direction)
        debt.counterpartyName = trimmedName
        debt.amountCents = cents
        debt.direction = direction
        return debt
    }
}
