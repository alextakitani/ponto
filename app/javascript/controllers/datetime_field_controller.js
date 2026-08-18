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
//
// O espelho é SEGMENTADO, como o widget nativo: clicar num grupo (dia, mês, ano, hora,
// minuto, segundo) seleciona o grupo inteiro, digitar SUBSTITUI o valor e pula pro
// próximo quando completa, ←/→ e Tab andam entre grupos e ↑/↓ incrementam. Isso é
// possível porque o texto tem LARGURA FIXA ("dd/mm/yyyy hh:mm:ss" — o CSS aplica
// `tabular-nums`), então cada segmento ocupa sempre os mesmos offsets.
export default class extends Controller {
  static targets = ["native", "text"]
  static values = { format: { type: String, default: "dmy" } }

  // Cada segmento: chave da parte, largura em caracteres e limites pro incremento.
  // `max` do dia é 31 — a validação real (31/02) vive no `valid()`, que roda depois.
  static SEGMENTS = {
    day: { size: 2, min: 1, max: 31 },
    month: { size: 2, min: 1, max: 12 },
    year: { size: 4, min: 1, max: 9999 },
    hour: { size: 2, min: 0, max: 23 },
    minute: { size: 2, min: 0, max: 59 },
    second: { size: 2, min: 0, max: 59 }
  }

  connect() {
    // Guarda de reentrância: `syncFromText` dispara "input" no nativo pra avisar o
    // `duration-fields`, e esse evento volta pra cá. Sem a flag, o retorno reescreveria
    // o texto que o usuário está digitando — e atribuir `.value` joga o cursor pro fim.
    this.syncing = false
    // Dígitos já digitados no segmento atual, pra saber quando ele "enche" e o foco
    // pula sozinho. Zera a cada troca de segmento.
    this.typed = 0
    // Instante do último pointerdown no campo. Ver `pointerDown`/`focusFromPointer`.
    this.pointedAt = null

    this.onNativeInput = this.syncFromNative.bind(this)
    this.onTextBlur = this.reformatText.bind(this)
    this.onKeyDown = this.keyDown.bind(this)
    this.onPointerDown = this.pointerDown.bind(this)
    this.onPointerUp = this.pointerUp.bind(this)
    this.onFocus = this.focused.bind(this)
    this.onPaste = this.pasted.bind(this)

    // O `duration-fields` escreve direto no input nativo (recalculando o fim a partir
    // da duração) e avisa com um "input" — por isso ouvimos o nativo também, senão o
    // texto ficaria defasado.
    this.nativeTarget.addEventListener("input", this.onNativeInput)
    this.nativeTarget.addEventListener("change", this.onNativeInput)
    this.textTarget.addEventListener("blur", this.onTextBlur)
    this.textTarget.addEventListener("keydown", this.onKeyDown)
    this.textTarget.addEventListener("pointerdown", this.onPointerDown)
    this.textTarget.addEventListener("pointerup", this.onPointerUp)
    this.textTarget.addEventListener("focus", this.onFocus)
    this.textTarget.addEventListener("paste", this.onPaste)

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
    this.textTarget.removeEventListener("blur", this.onTextBlur)
    this.textTarget.removeEventListener("keydown", this.onKeyDown)
    this.textTarget.removeEventListener("pointerdown", this.onPointerDown)
    this.textTarget.removeEventListener("pointerup", this.onPointerUp)
    this.textTarget.removeEventListener("focus", this.onFocus)
    this.textTarget.removeEventListener("paste", this.onPaste)
  }

  // ── Layout dos segmentos ────────────────────────────────────────────────────────
  //
  // Ordem visual conforme o locale. "dd/mm/yyyy hh:mm:ss" vs "mm/dd/yyyy hh:mm:ss";
  // a HORA é sempre 24h nos dois.
  get segmentOrder() {
    const date = this.formatValue === "mdy" ? ["month", "day"] : ["day", "month"]
    return [...date, "year", "hour", "minute", "second"]
  }

  // Offsets de início/fim de cada segmento no texto. São constantes (largura fixa),
  // mas calculamos a partir da ordem pra não espalhar números mágicos pelo controller.
  get segmentRanges() {
    let start = 0
    return this.segmentOrder.map((key) => {
      const { size } = this.constructor.SEGMENTS[key]
      const range = { key, start, end: start + size }
      start = range.end + 1 // +1 pelo separador ("/" ou ":" ou " ")
      return range
    })
  }

  // Em qual segmento cai um offset do texto. Clique num separador vai pro segmento
  // anterior — é o que o widget nativo faz.
  segmentAt(position) {
    const ranges = this.segmentRanges
    const found = ranges.find((range) => position >= range.start && position <= range.end)
    return found || ranges[ranges.length - 1]
  }

  get currentSegment() {
    return this.segmentAt(this.textTarget.selectionStart)
  }

  // Seleciona o segmento inteiro. É o coração do comportamento pedido: clicar na hora
  // deixa "10" selecionado pra ser substituído.
  selectSegment(range) {
    this.typed = 0
    this.textTarget.setSelectionRange(range.start, range.end)
  }

  // Navega pela CHAVE do segmento, não por identidade: `segmentRanges` é um getter e
  // devolve objetos novos a cada leitura, então `indexOf` nunca casaria.
  moveSegment(offset) {
    const ranges = this.segmentRanges
    const index = ranges.findIndex((range) => range.key === this.currentSegment.key)
    const next = ranges[index + offset]
    if (next) this.selectSegment(next)
    return Boolean(next)
  }

  // ── Eventos ─────────────────────────────────────────────────────────────────────

  // Num clique com o campo ainda sem foco a ordem é pointerdown → focus → pointerup,
  // e o `focus` não sabe ONDE o usuário clicou. Guardamos o instante do pointerdown
  // pro `focused()` reconhecer que o foco veio de um ponteiro e sair do caminho: quem
  // decide o segmento nesse caso é o `pointerup`. Um timestamp em vez de um booleano
  // porque o booleano dependia de qual rAF rodava primeiro e ficava preso em `true`
  // quando o campo já estava focado (o `focus` nem dispara), travando o próximo clique.
  pointerDown() {
    this.pointedAt = performance.now()
  }

  // Clique/toque: deixa o browser posicionar o cursor e, no frame seguinte, expande a
  // seleção pro segmento inteiro. Um arraste que selecionou vários caracteres é
  // respeitado (o usuário quis selecionar à mão).
  pointerUp() {
    const dragged = this.textTarget.selectionStart !== this.textTarget.selectionEnd
    if (dragged) return

    this.afterEvent(() => this.selectSegment(this.currentSegment))
  }

  // Tab/foco programático cai no primeiro segmento — mas só quando o foco NÃO veio de
  // um clique, senão sobrescreveríamos o segmento que o usuário escolheu.
  focused() {
    this.afterEvent(() => {
      if (this.focusFromPointer) return
      if (document.activeElement !== this.textTarget) return
      if (this.textTarget.selectionStart !== this.textTarget.selectionEnd) return
      this.selectSegment(this.segmentRanges[0])
    })
  }

  // O browser só reposiciona o cursor DEPOIS dos nossos handlers, então a seleção do
  // segmento tem que esperar o evento terminar. Usamos `setTimeout` em vez de
  // `requestAnimationFrame`: o rAF não roda enquanto a aba está em segundo plano, e aí
  // o clique não selecionava nada — o campo ficava com o cursor solto no meio do grupo.
  afterEvent(callback) {
    setTimeout(callback, 0)
  }

  // O pointerdown que originou este foco acabou de acontecer? A janela é curta porque
  // só cobre o intervalo pointerdown → focus → rAF do mesmo clique.
  get focusFromPointer() {
    return this.pointedAt !== null && performance.now() - this.pointedAt < 700
  }

  // O campo é estruturado: em vez de deixar o input editar o texto livremente (o que
  // permitiria apagar separadores e desalinhar tudo), interceptamos as teclas e
  // reescrevemos o segmento. Atalhos com modificador seguem passando (copiar, colar).
  keyDown(event) {
    if (event.metaKey || event.ctrlKey || event.altKey) return

    const segment = this.currentSegment

    if (event.key === "ArrowLeft") {
      event.preventDefault()
      this.moveSegment(-1)
    } else if (event.key === "ArrowRight") {
      event.preventDefault()
      this.moveSegment(1)
    } else if (event.key === "ArrowUp") {
      event.preventDefault()
      this.step(segment, 1)
    } else if (event.key === "ArrowDown") {
      event.preventDefault()
      this.step(segment, -1)
    } else if (event.key === "Tab") {
      // Só engolimos o Tab enquanto houver segmento seguinte; no último, deixa o foco
      // sair do campo normalmente.
      if (this.moveSegment(event.shiftKey ? -1 : 1)) event.preventDefault()
    } else if (event.key === "Backspace" || event.key === "Delete") {
      event.preventDefault()
      this.zero(segment)
    } else if (/^\d$/.test(event.key)) {
      event.preventDefault()
      this.typeDigit(segment, event.key)
    } else if (event.key.length === 1) {
      // Letras e pontuação não têm o que fazer num campo numérico. Separadores
      // ("/" ":" " ") avançam de segmento, como no widget nativo.
      event.preventDefault()
      if (/[\/.\-:\s]/.test(event.key)) this.moveSegment(1)
    }
  }

  // Colar uma data inteira ("03/07/2026 08:00:00") continua funcionando: parseia o
  // texto colado e reescreve o campo todo.
  pasted(event) {
    const text = event.clipboardData?.getData("text")
    if (!text) return

    event.preventDefault()
    const parts = this.parseLocal(text)
    if (!parts) return

    this.commit(parts)
    this.selectSegment(this.segmentRanges[0])
  }

  // ── Edição de um segmento ───────────────────────────────────────────────────────

  // Digitar num segmento SUBSTITUI o valor. O 1º dígito zera o resto ("10" + "0" →
  // "00"), o 2º completa ("00" + "8" → "08") e aí o foco pula pro próximo segmento.
  // Quando o 1º dígito já não pode receber um segundo (digitar "5" na hora, pois 5x
  // não existe), pulamos na hora — igual ao nativo.
  typeDigit(segment, digit) {
    const { size } = this.constructor.SEGMENTS[segment.key]
    const current = this.readSegment(segment)

    const raw = this.typed === 0 ? digit : `${current}${digit}`.slice(-size)
    this.typed += 1

    this.writeSegment(segment, raw.padStart(size, "0"))

    const full = this.typed >= size
    const overflow = this.typed < size && !this.canExtend(segment, raw)
    if (full || overflow) {
      if (!this.moveSegment(1)) this.selectSegment(segment)
    } else {
      this.textTarget.setSelectionRange(segment.start, segment.end)
    }
  }

  // Ainda cabe mais um dígito? "0" na hora sim (pode virar 08); "5" não (5x > 23).
  canExtend(segment, raw) {
    const { max, size } = this.constructor.SEGMENTS[segment.key]
    return parseInt(`${raw}0`.padEnd(size, "0"), 10) <= max
  }

  // ↑/↓ no segmento, com wrap nos limites. O dia/mês inválido é resolvido no commit.
  step(segment, direction) {
    const { min, max } = this.constructor.SEGMENTS[segment.key]
    const current = parseInt(this.readSegment(segment), 10) || 0

    let next = current + direction
    if (next > max) next = min
    if (next < min) next = max

    this.writeSegment(segment, String(next))
    this.selectSegment(segment)
  }

  zero(segment) {
    const { min } = this.constructor.SEGMENTS[segment.key]
    this.writeSegment(segment, String(min))
    this.selectSegment(segment)
  }

  readSegment(segment) {
    return this.textTarget.value.slice(segment.start, segment.end)
  }

  // Escreve o segmento e propaga pro nativo. Nunca reconstruímos a string inteira aqui
  // (isso renormalizaria os outros segmentos no meio da edição): trocamos só a fatia.
  writeSegment(segment, digits) {
    const { size } = this.constructor.SEGMENTS[segment.key]
    const padded = String(digits).padStart(size, "0").slice(-size)
    const text = this.textTarget.value

    this.textTarget.value = text.slice(0, segment.start) + padded + text.slice(segment.end)
    this.syncFromText()
  }

  // ── Espelhamento com o input nativo ─────────────────────────────────────────────

  // ISO do input nativo → texto legível em 24h.
  syncFromNative() {
    if (this.syncing) return

    const parts = this.parseIso(this.nativeTarget.value)
    this.writeText(parts ? this.formatLocal(parts) : "")
  }

  // Escreve o texto INTEIRO preservando o segmento selecionado. Atribuir `.value` num
  // input colapsa a seleção pro fim, então guardamos e restauramos a seleção.
  writeText(value) {
    if (this.textTarget.value === value) return

    const focused = document.activeElement === this.textTarget
    const { selectionStart, selectionEnd } = this.textTarget

    this.textTarget.value = value
    if (!focused) return

    const limit = value.length
    this.textTarget.setSelectionRange(Math.min(selectionStart, limit), Math.min(selectionEnd, limit))
  }

  // Texto → ISO no input nativo. Enquanto o texto não formar uma data válida (o
  // usuário está no meio da edição, ou montou 31/02) NÃO mexemos no nativo, pra não
  // apagar um valor bom.
  syncFromText() {
    const parts = this.parseLocal(this.textTarget.value)
    if (!parts) return

    this.nativeTarget.value = this.formatIso(parts)

    // Notifica o `duration-fields`, que escuta "input" no campo nativo. A flag impede
    // que o nosso próprio listener reescreva o texto sob o cursor do usuário.
    this.syncing = true
    try {
      this.nativeTarget.dispatchEvent(new Event("input", { bubbles: true }))
    } finally {
      this.syncing = false
    }
  }

  // Escreve partes já validadas nos dois inputs (usado pelo paste).
  commit(parts) {
    this.writeText(this.formatLocal(parts))
    this.syncFromText()
  }

  // Ao sair do campo, normaliza o que ficou. Um segmento que ficou inválido em
  // conjunto (31/02, montado dígito a dígito) volta pro valor do nativo, que só
  // recebeu datas válidas — assim nunca sobra lixo na tela.
  reformatText() {
    const parts = this.parseLocal(this.textTarget.value)
    if (parts) {
      this.writeText(this.formatLocal(parts))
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
  // 20xx. Tolerante na entrada (colar/autofill), estrito na saída.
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
