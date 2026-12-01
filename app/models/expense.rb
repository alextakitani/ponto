# Despesa repassada ao cliente num mês (Q81): uma linha de valor sem tempo, que entra
# nos totais e no export do relatório. O valor está na moeda do CLIENTE e é um
# snapshot (Q10/Q11): a cotação usada fica gravada e não é recalculada.
#
# `amount_cents` nil = conversão PENDENTE (a cotação falhou). Conta zero nos totais e
# o relatório sinaliza; o job tenta de novo, e o usuário pode digitar à mão.
class Expense < ApplicationRecord
  include AmountInput

  belongs_to :user
  belongs_to :client
  belongs_to :recurring_expense, optional: true

  scope :pending, -> { where(amount_cents: nil) }

  validates :description, presence: true
  validates :spent_on, presence: true
  validate :client_belongs_to_user

  before_validation :snapshot_client_currency, on: :create
  # Valor corrigido à mão: a cotação gravada deixa de explicá-lo.
  before_save { self.exchange_rate = nil if amount_cents_changed? && !exchange_rate_changed? }

  def pending?
    amount_cents.nil?
  end

  # Resolve o valor na moeda do cliente a partir da origem. Mesma moeda = cópia; senão
  # converte pela cotação do dia da despesa. Sem cotação, fica pendente.
  # Não salva: quem chama decide (a busca da cotação fica fora de transação).
  def resolve_amount(rate_lookup)
    self.currency ||= client.currency

    if source_currency == currency
      self.amount_cents = source_amount_cents
    elsif (rate = rate_lookup.call(from: source_currency, to: currency, on: spent_on))
      self.exchange_rate = rate
      self.amount_cents = ExchangeRate.convert(source_amount_cents, from: source_currency, to: currency, rate: rate)
    end
  end

  def convert!(rate_lookup)
    resolve_amount(rate_lookup)
    save!
  end

  private
    def snapshot_client_currency
      self.currency ||= client&.currency
    end

    def client_belongs_to_user
      errors.add(:client, :invalid) if client && client.user_id != user_id
    end
end
