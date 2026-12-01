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
  #
  # Cliente arquivado: a marca d'água avança SEM gerar — desarquivar não despeja os
  # meses parados de uma vez. A cotação é buscada FORA da transação (é HTTP; não
  # segura o lock de escrita do SQLite).
  def generate_due_expenses(today: user_today, rate_lookup: ExchangeRate.method(:fetch))
    while (month_end = generated_through.next_day.end_of_month) <= today
      expense = build_expense_for(month_end, rate_lookup) unless client.archived?

      transaction do
        expense&.save!
        update!(generated_through: month_end)
      end
    end
  end

  # Prévia (Q81, opção A de 01/12): os meses do período que a regra ainda vai gerar,
  # com o valor ESTIMADO pela cotação de hoje. Não grava nada; não entra nos totais
  # nem no export — só na tela e na previsão. nil no valor = cotação indisponível.
  Scheduled = Data.define(:recurring_expense, :spent_on, :amount_cents, :currency)

  def scheduled_within(first_date, last_date, today:, rate_lookup: ExchangeRate.method(:cached_fetch))
    return [] if client.archived?

    month_ends = []
    month_end = generated_through.next_day.end_of_month
    while month_end <= last_date
      month_ends << month_end if month_end >= first_date && month_end >= today
      month_end = month_end.next_day.end_of_month
    end
    return [] if month_ends.empty?

    estimate = estimated_amount_cents(today, rate_lookup)
    month_ends.map { Scheduled.new(self, _1, estimate, client.currency) }
  end

  private
    def estimated_amount_cents(today, rate_lookup)
      return amount_cents if currency == client.currency

      if (rate = rate_lookup.call(from: currency, to: client.currency, on: today))
        ExchangeRate.convert(amount_cents, from: currency, to: client.currency, rate: rate)
      end
    end

    def build_expense_for(month_end, rate_lookup)
      expenses.build(user: user, client: client, description: description, spent_on: month_end,
        source_amount_cents: amount_cents, source_currency: currency).tap { _1.resolve_amount(rate_lookup) }
    end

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
