# JSON de uma despesa do mês (Q81/Q73). Escalares — nunca Money cru (Q11).
# amount_cents null = conversão pendente.
json.extract! expense, :id, :client_id, :recurring_expense_id, :description, :spent_on,
  :amount_cents, :currency, :source_amount_cents, :source_currency, :created_at, :updated_at
json.exchange_rate expense.exchange_rate&.to_s
