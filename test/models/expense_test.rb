require "test_helper"

class ExpenseTest < ActiveSupport::TestCase
  setup do
    @user = create_user(email: "dono@example.com")
    @client = @user.clients.create!(name: "Acme", currency: "EUR")
  end

  test "corrigir o valor à mão descarta a cotação, que deixou de explicá-lo" do
    expense = @user.expenses.create!(client: @client, description: "Claude", spent_on: Date.new(2026, 11, 30),
      amount_cents: 9179, source_amount_cents: 10000, source_currency: "USD", exchange_rate: "0.91794")

    expense.update!(amount: "92,50")

    assert_equal 9250, expense.amount_cents
    assert_nil expense.exchange_rate
  end

  test "salvar sem mexer no valor mantém a cotação" do
    expense = @user.expenses.create!(client: @client, description: "Claude", spent_on: Date.new(2026, 11, 30),
      amount_cents: 9179, source_amount_cents: 10000, source_currency: "USD", exchange_rate: "0.91794")

    expense.update!(description: "Assinatura do Claude", amount: "91,79")

    assert_equal BigDecimal("0.91794"), expense.exchange_rate
  end
end
