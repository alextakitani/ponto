# Despesa mensal repassada a um cliente (Q81) — ex.: a assinatura do Claude, US$ 100
# por mês, paga pelo cliente. No último dia de cada mês (no fuso do user) vira uma
# Expense na moeda do cliente, convertida pela cotação do dia e congelada.
#
# `generated_through` é a marca d'água: o último fim de mês já gerado. Nasce no fim do
# mês ANTERIOR à criação — a regra nunca retroage pra meses já faturados — e só avança.
# Apagar a Expense de um mês, portanto, é "pular" aquele mês: ela não volta.
class RecurringExpense < ApplicationRecord
  include AmountInput

  belongs_to :user
  belongs_to :client
  # A FK do banco anula o vínculo quando a regra é apagada; as despesas já geradas
  # ficam (são histórico faturado).
  has_many :expenses, dependent: :nullify

  normalizes :currency, with: ->(value) { value.to_s.strip.upcase.presence }

  validates :description, presence: true
  validates :amount_cents, presence: true
  validates :currency, presence: true
  validate :currency_must_be_known
  validate :client_belongs_to_user

  before_validation :start_watermark, on: :create

  # Gera as despesas dos meses fechados desde a marca d'água até `today` (inclusive o
  # mês corrente se hoje é o último dia). Recupera meses perdidos se o job falhou.
  # `rate_lookup` é injetável pra os testes não tocarem a rede.
  def generate_due_expenses(today: user_today, rate_lookup: ExchangeRate.method(:fetch))
    return if client.archived?

    while (month_end = generated_through.next_day.end_of_month) <= today
      transaction do
        expenses.create!(user: user, client: client, description: description, spent_on: month_end,
          source_amount_cents: amount_cents, source_currency: currency).convert!(rate_lookup)
        update!(generated_through: month_end)
      end
    end
  end

  private
    def user_today
      Time.current.in_time_zone(user.time_zone).to_date
    end

    def start_watermark
      self.generated_through ||= user_today.beginning_of_month.prev_day if user
    end

    def currency_must_be_known
      errors.add(:currency, :unknown_currency) if currency.present? && Money::Currency.find(currency).nil?
    end

    def client_belongs_to_user
      errors.add(:client, :invalid) if client && client.user_id != user_id
    end
end
