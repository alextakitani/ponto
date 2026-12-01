# JSON de uma despesa recorrente (Q81/Q73). Escalares — nunca Money cru (Q11).
json.extract! recurring_expense, :id, :client_id, :description, :amount_cents, :currency, :generated_through, :created_at, :updated_at
