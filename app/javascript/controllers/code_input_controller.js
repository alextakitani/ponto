import { Controller } from "@hotwired/stimulus"

// Entrada do magic code em 6 caixas (uma por dígito). Genuinamente client-side
// (teclado dígito-a-dígito, colar dividido, auto-submit) — Frame/Stream não
// resolvem. Mantém um campo escondido `code` com o valor concatenado, que é o
// que o form realmente envia. Ao completar os 6 dígitos, submete sozinho.
export default class extends Controller {
  static targets = ["box", "hidden", "submit"]

  connect() {
    // Só dígitos e no máximo 1 char por caixa já vêm do markup (maxlength/inputmode);
    // aqui garantimos foco inicial na primeira caixa vazia.
    this.submitted = false
    this.focusFirstEmpty()
  }

  // Digitou numa caixa: fica só o último dígito, avança o foco e sincroniza.
  input(event) {
    if (this.submitted) return

    const box = event.target
    const digit = box.value.replace(/\D/g, "").slice(-1)
    box.value = digit

    if (digit) this.focusNext(box)
    this.sync()
  }

  // Backspace numa caixa vazia volta pra anterior (apagando o dígito de lá).
  keydown(event) {
    if (this.submitted) return

    const box = event.target

    if (event.key === "Backspace" && box.value === "") {
      const prev = this.previousBox(box)
      if (prev) {
        prev.value = ""
        prev.focus()
        event.preventDefault()
        this.sync()
      }
    } else if (event.key === "ArrowLeft") {
      this.previousBox(box)?.focus()
    } else if (event.key === "ArrowRight") {
      this.nextBox(box)?.focus()
    }
  }

  // Colar em QUALQUER caixa distribui os dígitos por todas e tenta o login.
  paste(event) {
    event.preventDefault()
    if (this.submitted) return

    const digits = (event.clipboardData?.getData("text") || "")
      .replace(/\D/g, "")
      .slice(0, this.boxTargets.length)

    if (!digits) return

    this.boxTargets.forEach((box, i) => (box.value = digits[i] || ""))
    this.sync()

    const lastFilled = Math.min(digits.length, this.boxTargets.length) - 1
    this.boxTargets[lastFilled]?.focus()
  }

  // Concatena as caixas no campo escondido e auto-submete quando completo.
  // O código é de USO ÚNICO: um segundo POST com o mesmo código falha o consume
  // e o `ensure_email_pending` joga o usuário de volta na tela de e-mail. No
  // celular isso acontecia de verdade — o auto-submit logava e o toque no botão
  // "Entrar", ainda alcançável durante o redirect, deslogava a tela. Por isso a
  // trava: um submit por montagem do form.
  sync() {
    if (this.submitted) return

    const code = this.boxTargets.map((box) => box.value).join("")
    this.hiddenTarget.value = code

    if (code.length === this.boxTargets.length) {
      this.lock()
      this.element.requestSubmit()
    }
  }

  // Impede o segundo submit também na mão do usuário: some com o caminho do
  // toque (botão desabilitado) e congela as caixas.
  lock() {
    this.submitted = true
    this.boxTargets.forEach((box) => (box.readOnly = true))
    if (this.hasSubmitTarget) this.submitTarget.disabled = true
  }

  focusNext(box) {
    this.nextBox(box)?.focus()
  }

  focusFirstEmpty() {
    const empty = this.boxTargets.find((box) => box.value === "")
    ;(empty || this.boxTargets[0])?.focus()
  }

  nextBox(box) {
    return this.boxTargets[this.boxTargets.indexOf(box) + 1]
  }

  previousBox(box) {
    return this.boxTargets[this.boxTargets.indexOf(box) - 1]
  }
}
