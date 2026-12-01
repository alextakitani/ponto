# Despesas repassadas ao cliente (Q81): uma regra mensal (RecurringExpense) gera, no
# último dia de cada mês, uma Expense com o valor JÁ convertido pra moeda do cliente e
# congelado (snapshot, como a rate do TimeEntry — Q10/Q11).
class CreateRecurringExpensesAndExpenses < ActiveRecord::Migration[8.1]
  def change
    create_table :recurring_expenses do |t|
      t.references :user, null: false, foreign_key: true
      t.references :client, null: false, foreign_key: true
      t.string :description, null: false
      t.integer :amount_cents, null: false
      t.string :currency, null: false
      # Marca d'água: último fim de mês já gerado. Só gera meses DEPOIS dela — apagar
      # a despesa de um mês não a ressuscita, e a regra nunca retroage.
      t.date :generated_through, null: false
      t.timestamps
    end

    create_table :expenses do |t|
      t.references :user, null: false, foreign_key: true
      t.references :client, null: false, foreign_key: true
      t.references :recurring_expense, foreign_key: { on_delete: :nullify }
      t.string :description, null: false
      t.date :spent_on, null: false
      # Na moeda do cliente. nil = conversão pendente (a cotação falhou).
      t.integer :amount_cents
      t.string :currency, null: false
      # Origem da conversão (ex.: US$ 100 × 0,91794) — só quando houve câmbio.
      t.integer :source_amount_cents
      t.string :source_currency
      t.decimal :exchange_rate, precision: 18, scale: 8
      t.timestamps

      t.index [ :user_id, :spent_on ]
      t.index [ :recurring_expense_id, :spent_on ], unique: true
    end
  end
end
