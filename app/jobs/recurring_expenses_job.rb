# Roda de hora em hora (config/recurring.yml): o "último dia do mês" depende do fuso
# de cada user, e a marca d'água torna as rodadas sem nada a fazer um no-op. Também
# retenta as despesas que ficaram pendentes por falha na cotação (Q81).
class RecurringExpensesJob < ApplicationJob
  def perform
    RecurringExpense.includes(:user, :client).find_each(&:generate_due_expenses)
    Expense.pending.where.not(source_amount_cents: nil).find_each do |expense|
      expense.convert!(ExchangeRate.method(:fetch))
    end
  end
end
