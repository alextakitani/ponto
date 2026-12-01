# Parsing determinístico de valor monetário digitado, INDEPENDENTE de locale (ver o
# porquê em MonetizableRate). Aceita dígitos com separadores "."/"," e espaços.
# Heurística: o ÚLTIMO separador seguido de 1–2 dígitos até o fim é o DECIMAL; todos
# os outros são MILHAR (descartados).
#   "150,00"/"150.00" -> 150 · "1.500,00"/"1,500.00" -> 1500 · "1500" -> 1500
#   "1.500" -> 1500 (ponto é milhar, não decimal) · "150,5" -> 150.5
# Retorna um BigDecimal, ou nil quando não dá pra parsear ("abc", "12,34,56", ...).
module AmountParser
  extend self

  def parse(raw)
    cleaned = raw.to_s.gsub(/\s+/, "")
    return nil if cleaned.empty?

    sign = cleaned.start_with?("-") ? "-" : ""
    digits = cleaned.sub(/\A[+-]/, "")
    return nil unless digits.match?(/\A[\d.,]+\z/)

    if (m = digits.match(/[.,](\d{1,2})\z/))
      int_raw = digits[0...m.begin(0)]
      frac_part = m[1]
    else
      int_raw = digits
      frac_part = "0"
    end

    int_part = normalize_thousands(int_raw)
    return nil if int_part.nil?

    BigDecimal("#{sign}#{int_part}.#{frac_part}")
  end

  private
    # A parte inteira: ou é só dígitos ("1500"), ou grupos de milhar separados por UM
    # único tipo de separador, com o 1º grupo de 1–3 dígitos e os demais de EXATAMENTE
    # 3 ("1.500", "1,500,000"). "12,34,56" e mistos ("1.500,000") são inválidos → nil.
    def normalize_thousands(int_raw)
      return nil if int_raw.empty?
      return int_raw if int_raw.match?(/\A\d+\z/)

      seps = int_raw.scan(/[.,]/).uniq
      return nil unless seps.size == 1

      # split(-1) preserva grupos vazios ("1..") — queremos rejeitá-los.
      groups = int_raw.split(seps.first, -1)
      return nil unless groups.first.match?(/\A\d{1,3}\z/)
      return nil unless groups.drop(1).all? { |g| g.match?(/\A\d{3}\z/) }

      groups.join
    end
end
