import { Controller } from "@hotwired/stimulus"

// Seleção da edição em massa (Detailed do relatório). Só o client-side puro:
// marcar/desmarcar todas, contar a seleção e mostrar a barra quando há ≥1. O
// submit é o PATCH normal do form de lote (turbo_stream recarrega o relatório).
export default class extends Controller {
  static targets = ["all", "item", "bar", "count"]
  static values = { one: String, other: String }

  toggleAll() {
    this.itemTargets.forEach((item) => { item.checked = this.allTarget.checked })
    this.refresh()
  }

  clear() {
    this.allTarget.checked = false
    this.toggleAll()
  }

  refresh() {
    const count = this.itemTargets.filter((item) => item.checked).length
    this.barTarget.hidden = count === 0
    this.countTarget.textContent = count === 1 ? this.oneValue : this.otherValue.replace("%{count}", count)
    this.allTarget.checked = count > 0 && count === this.itemTargets.length
    this.allTarget.indeterminate = count > 0 && count < this.itemTargets.length
  }

  // Linha trocada pelo form de edição inline (e de volta) entra/sai como target.
  itemTargetDisconnected() {
    if (this.hasBarTarget && this.hasAllTarget && this.hasCountTarget) this.refresh()
  }
}
