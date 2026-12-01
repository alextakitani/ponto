require "test_helper"

# Geração mensal das despesas repassadas (Q81): marca d'água, conversão congelada,
# recuperação de meses perdidos, pendência quando a cotação falha.
class RecurringExpenseTest < ActiveSupport::TestCase
  setup do
    @user = create_user(email: "dono@example.com")
    @client = @user.clients.create!(name: "Acme", currency: "EUR")
    @rate = ->(from:, to:, on:) { BigDecimal("0.91794") }
  end

  def rule(**attrs)
    travel_to(Time.utc(2026, 11, 10, 12)) do
      @client.recurring_expenses.create!(user: @user, description: "Assinatura do Claude", amount: "100,00", currency: "USD", **attrs)
    end
  end

  test "nasce com a marca d'água no fim do mês anterior — nunca retroage" do
    assert_equal Date.new(2026, 10, 31), rule.generated_through
  end

  test "não gera nada antes do último dia do mês" do
    recurring = rule

    assert_no_difference -> { Expense.count } do
      recurring.generate_due_expenses(today: Date.new(2026, 11, 29), rate_lookup: @rate)
    end
  end

  test "no último dia do mês gera a despesa convertida e congela a cotação" do
    recurring = rule
    recurring.generate_due_expenses(today: Date.new(2026, 11, 30), rate_lookup: @rate)

    expense = recurring.expenses.sole
    assert_equal Date.new(2026, 11, 30), expense.spent_on
    assert_equal 9179, expense.amount_cents # US$ 100 × 0,91794 = € 91,794 → HALF_UP
    assert_equal "EUR", expense.currency
    assert_equal [ 10000, "USD" ], [ expense.source_amount_cents, expense.source_currency ]
    assert_equal BigDecimal("0.91794"), expense.exchange_rate
    assert_equal Date.new(2026, 11, 30), recurring.reload.generated_through
  end

  test "rodar de novo no mesmo dia não duplica" do
    recurring = rule
    2.times { recurring.generate_due_expenses(today: Date.new(2026, 11, 30), rate_lookup: @rate) }

    assert_equal 1, recurring.expenses.count
  end

  test "recupera os meses perdidos quando o job ficou parado" do
    recurring = rule
    recurring.generate_due_expenses(today: Date.new(2027, 1, 5), rate_lookup: @rate)

    assert_equal [ Date.new(2026, 11, 30), Date.new(2026, 12, 31) ], recurring.expenses.order(:spent_on).pluck(:spent_on)
  end

  test "apagar a despesa de um mês pula o mês — não volta" do
    recurring = rule
    recurring.generate_due_expenses(today: Date.new(2026, 11, 30), rate_lookup: @rate)
    recurring.expenses.sole.destroy!

    recurring.generate_due_expenses(today: Date.new(2026, 11, 30), rate_lookup: @rate)

    assert_equal 0, recurring.expenses.count
  end

  test "mesma moeda do cliente copia o valor sem cotação" do
    recurring = rule(currency: "EUR", amount: "50")
    recurring.generate_due_expenses(today: Date.new(2026, 11, 30), rate_lookup: ->(**) { flunk "sem câmbio" })

    expense = recurring.expenses.sole
    assert_equal 5000, expense.amount_cents
    assert_nil expense.exchange_rate
  end

  test "cotação indisponível gera a despesa PENDENTE, e a nova tentativa a resolve" do
    recurring = rule
    recurring.generate_due_expenses(today: Date.new(2026, 11, 30), rate_lookup: ->(**) { nil })

    expense = recurring.expenses.sole
    assert expense.pending?

    expense.convert!(@rate)
    assert_equal 9179, expense.reload.amount_cents
  end

  test "cliente arquivado não gera despesa" do
    recurring = rule
    @client.update!(archived_at: Time.current)

    recurring.generate_due_expenses(today: Date.new(2026, 11, 30), rate_lookup: @rate)

    assert_empty recurring.expenses
    assert_equal Date.new(2026, 11, 30), recurring.reload.generated_through
  end

  test "desarquivar o cliente não despeja os meses em que ficou arquivado" do
    recurring = rule
    @client.update!(archived_at: Time.current)
    recurring.generate_due_expenses(today: Date.new(2027, 1, 31), rate_lookup: @rate)
    @client.update!(archived_at: nil)

    recurring.generate_due_expenses(today: Date.new(2027, 2, 28), rate_lookup: @rate)

    assert_equal [ Date.new(2027, 2, 28) ], recurring.expenses.pluck(:spent_on)
  end

  test "cliente de outra conta é rejeitado (Q23)" do
    other_client = create_user(email: "alheio@example.com").clients.create!(name: "Outro", currency: "EUR")
    recurring = @user.recurring_expenses.new(client: other_client, description: "X", amount: "1", currency: "EUR")

    assert_not recurring.valid?
    assert recurring.errors.include?(:client)
  end

  test "valor digitado inválido vira erro, não exceção" do
    recurring = @client.recurring_expenses.new(user: @user, description: "X", amount: "abc", currency: "USD")

    assert_not recurring.valid?
    assert recurring.errors.include?(:amount)
  end

  test "prévia: o mês corrente ainda não gerado, estimado pela cotação de hoje" do
    recurring = rule
    scheduled = recurring.scheduled_within(Date.new(2026, 11, 1), Date.new(2026, 11, 30), today: Date.new(2026, 11, 10), rate_lookup: @rate)

    assert_equal [ [ Date.new(2026, 11, 30), 9179, "EUR" ] ], scheduled.map { [ _1.spent_on, _1.amount_cents, _1.currency ] }
  end

  test "prévia some depois que o mês foi gerado, e não existe pra mês passado" do
    recurring = rule
    recurring.generate_due_expenses(today: Date.new(2026, 11, 30), rate_lookup: @rate)

    assert_empty recurring.scheduled_within(Date.new(2026, 11, 1), Date.new(2026, 11, 30), today: Date.new(2026, 11, 30), rate_lookup: @rate)
    assert_empty rule.scheduled_within(Date.new(2026, 10, 1), Date.new(2026, 10, 31), today: Date.new(2026, 11, 10), rate_lookup: @rate)
  end

  test "prévia sem cotação fica sem valor" do
    scheduled = rule.scheduled_within(Date.new(2026, 11, 1), Date.new(2026, 11, 30), today: Date.new(2026, 11, 10), rate_lookup: ->(**) { nil })

    assert_nil scheduled.sole.amount_cents
  end
end
