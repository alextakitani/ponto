import { Controller } from "@hotwired/stimulus"

// Campo de data/hora em formato FIXO de 24h (Fizzy #19).
//
// Por que existe: o widget nativo do `input[type=datetime-local]` é renderizado no
// locale do NAVEGADOR, não no `lang` da página — Chrome ignora o `lang="pt-BR"` e
// mostra AM/PM pra quem tem o browser em inglês. Não há atributo HTML que force 24h.
//
// Desenho: o input nativo continua sendo a FONTE DA VERDADE (mantém o `name`, o valor
// ISO e os targets do `duration-fields`); ele só fica escondido. Por cima renderizamos
// um input de TEXTO que exibe e aceita o formato local em 24h. Os dois se espelham.
// Assim o servidor, o `duration-fields` e os testes seguem falando ISO — só a
// apresentação muda.
export default class extends Controller {
  static targets = ["native", "text"]
  static values = { format: { type: String, default: "dmy" } }

  connect() {
    this.onNativeInput = this.syncFromNative.bind(this)
    this.onTextInput = this.syncFromText.bind(this)
    this.onTextBlur = this.reformatText.bind(this)

    // O `duration-fields` escreve direto no input nativo e dispara "input" — por isso
    // ouvimos o nativo também, senão o texto ficaria defasado ao editar a duração.
    this.nativeTarget.addEventListener("input", this.onNativeInput)
    this.nativeTarget.addEventListener("change", this.onNativeInput)
    this.textTarget.addEventListener("input", this.onTextInput)
    this.textTarget.addEventListener("blur", this.onTextBlur)

    this.syncFromNative()

    // Progressive enhancement: o markup nasce com o nativo visível e o texto oculto,
    // então sem JS o campo continua utilizável. Só aqui trocamos.
    this.textTarget.hidden = false
    this.nativeTarget.hidden = true
  }

  disconnect() {
    // Turbo pode reaproveitar este DOM (cache/morph): devolve o estado do markup.
    this.nativeTarget.hidden = false
    this.textTarget.hidden = true

    this.nativeTarget.removeEventListener("input", this.onNativeInput)
    this.nativeTarget.removeEventListener("change", this.onNativeInput)
    this.textTarget.removeEventListener("input", this.onTextInput)
    this.textTarget.removeEventListener("blur", this.onTextBlur)
  }

  // ISO do input nativo → texto legível em 24h.
  syncFromNative() {
    const parts = this.parseIso(this.nativeTarget.value)
    this.textTarget.value = parts ? this.formatLocal(parts) : ""
  }

  // Texto digitado → ISO no input nativo. Enquanto o texto for inválido (o usuário
  // ainda está digitando) NÃO mexemos no nativo, pra não apagar um valor bom no meio
  // da edição.
  syncFromText() {
    const parts = this.parseLocal(this.textTarget.value)
    if (!parts) return

    this.nativeTarget.value = this.formatIso(parts)
    // Notifica o `duration-fields`, que escuta "input" no campo nativo.
    this.nativeTarget.dispatchEvent(new Event("input", { bubbles: true }))
  }

  // Ao sair do campo, normaliza o que ficou ("3/7/26 9:5" → "03/07/2026 09:05:00").
  // Texto irrecuperável volta pro valor do nativo, pra nunca sobrar lixo na tela.
  reformatText() {
    const parts = this.parseLocal(this.textTarget.value)
    if (parts) {
      this.textTarget.value = this.formatLocal(parts)
    } else {
      this.syncFromNative()
    }
  }

  // "YYYY-MM-DDTHH:MM(:SS)" → partes. Trabalhamos com os componentes CRUS em vez de
  // `new Date`: evita a viagem por UTC e o fuso do browser, que desloca o horário
  // quando ele difere do fuso do usuário (Q23b).
  parseIso(value) {
    const match = String(value).match(/^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})(?::(\d{2}))?/)
    if (!match) return null

    return {
      year: match[1], month: match[2], day: match[3],
      hour: match[4], minute: match[5], second: match[6] || "00"
    }
  }

  // Aceita separadores / . - e horário com ou sem segundos. Ano de 2 dígitos vira
  // 20xx. Tolerante na entrada, estrito na saída.
  parseLocal(value) {
    const text = String(value).trim()
    if (!text) return null

    const match = text.match(
      /^(\d{1,4})[\/.\-](\d{1,2})[\/.\-](\d{1,4})[\sT]+(\d{1,2}):(\d{1,2})(?::(\d{1,2}))?$/
    )
    if (!match) return null

    const [first, second, third] = [match[1], match[2], match[3]]
    let day, month, year

    if (this.formatValue === "mdy") {
      [month, day, year] = [first, second, third]
    } else {
      [day, month, year] = [first, second, third]
    }

    const parts = {
      year: this.expandYear(year),
      month: this.pad(month), day: this.pad(day),
      hour: this.pad(match[4]), minute: this.pad(match[5]),
      second: this.pad(match[6] || "0")
    }

    return this.valid(parts) ? parts : null
  }

  // Rejeita 32/13, 25h, 61min e datas que não existem (31/02). O construtor de Date
  // "transborda" datas inválidas pro mês seguinte — comparamos de volta pra pegar isso.
  valid({ year, month, day, hour, minute, second }) {
    const [y, mo, d, h, mi, s] = [year, month, day, hour, minute, second].map(Number)

    if (mo < 1 || mo > 12 || d < 1 || d > 31) return false
    if (h > 23 || mi > 59 || s > 59) return false

    const date = new Date(y, mo - 1, d)
    return date.getFullYear() === y && date.getMonth() === mo - 1 && date.getDate() === d
  }

  expandYear(year) {
    const digits = String(year)
    if (digits.length === 4) return digits
    return String(2000 + parseInt(digits, 10)).padStart(4, "0")
  }

  pad(value) {
    return String(parseInt(value, 10)).padStart(2, "0")
  }

  formatIso({ year, month, day, hour, minute, second }) {
    return `${year}-${month}-${day}T${hour}:${minute}:${second}`
  }

  // Sempre 24h — é o ponto do controller. A ordem dia/mês segue o locale da página.
  formatLocal({ year, month, day, hour, minute, second }) {
    const date = this.formatValue === "mdy" ? `${month}/${day}/${year}` : `${day}/${month}/${year}`
    return `${date} ${hour}:${minute}:${second}`
  }
}
