# Aritmética de centavos em inteiros exatos (Q11). Dividir as horas em BigDecimal
# tem precisão finita e fazia o meio centavo exato arredondar pra baixo.
module Cents
  # numerator / denominator arredondado HALF_UP (meio pra longe do zero).
  def self.div_half_up(numerator, denominator)
    quotient = (2 * numerator.abs + denominator) / (2 * denominator)
    numerator.negative? ? -quotient : quotient
  end
end
