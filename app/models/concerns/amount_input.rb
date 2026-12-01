# Valor digitado em form ("100,00"/"100.00") pras despesas (Q81). Parser próprio e
# independente de locale (AmountParser — mesmo motivo do MonetizableRate). A conversão
# pra cents espera o before_validation, quando a `currency` já é a definitiva — a
# ordem de atribuição amount × currency não importa. Em branco = nil.
module AmountInput
  extend ActiveSupport::Concern

  included do
    before_validation :resolve_amount_input
    validate :amount_input_parseable
  end

  # O form re-renderizado com erro lê o campo de volta (texto como foi digitado).
  attr_reader :amount_input
  alias_method :amount, :amount_input

  def amount=(value)
    @amount_input = value
    @amount_input_given = true
  end

  private
    def resolve_amount_input
      return unless @amount_input_given

      @amount_input_given = false
      @amount_input_invalid = false
      return self.amount_cents = nil if @amount_input.blank?
      return unless Money::Currency.find(currency)

      parsed = AmountParser.parse(@amount_input.to_s)
      if parsed&.positive?
        self.amount_cents = Money.from_amount(parsed, currency).cents
      else
        @amount_input_invalid = true
      end
    end

    def amount_input_parseable
      errors.add(:amount, :invalid) if @amount_input_invalid
    end
end
