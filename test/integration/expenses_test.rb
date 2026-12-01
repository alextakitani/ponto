require "test_helper"

# Fluxo de controle das despesas repassadas (Q81): regra criada sob o cliente,
# despesa corrigida/apagada a partir do relatório, isolamento por user (Q23), JSON
# com escalares (Q73/Q11).
class ExpensesTest < ActionDispatch::IntegrationTest
  setup do
    @user = sign_in_as("dono@example.com")
    @client = @user.clients.create!(name: "Acme", currency: "EUR")
    @expense = @user.expenses.create!(client: @client, description: "Claude", spent_on: Date.new(2026, 11, 30),
      amount_cents: 9179, source_amount_cents: 10000, source_currency: "USD", exchange_rate: "0.91794")
  end

  test "criar regra recorrente pelo form do cliente" do
    get new_client_recurring_expense_path(@client)
    assert_response :success

    assert_difference -> { @client.recurring_expenses.count } do
      post client_recurring_expenses_path(@client), params: { recurring_expense: { description: "Claude", amount: "100,00", currency: "USD" } }
    end
    assert_redirected_to edit_client_path(@client)
    assert_equal 10000, @client.recurring_expenses.sole.amount_cents

    get edit_client_path(@client)
    assert_response :success
  end

  test "valor inválido ou em branco re-renderiza o form com 422 nos dois idiomas" do
    %w[pt-BR en].each do |locale|
      @user.update!(locale: locale)

      post client_recurring_expenses_path(@client), params: { recurring_expense: { description: "X", amount: "abc", currency: "USD" } }
      assert_response :unprocessable_entity

      post client_recurring_expenses_path(@client), params: { recurring_expense: { description: "X", amount: "", currency: "USD" } }
      assert_response :unprocessable_entity

      patch expense_path(@expense), params: { expense: { amount: "abc" } }
      assert_response :unprocessable_entity
    end
  end

  test "o relatório do mês renderiza com a despesa (com e sem agrupamento)" do
    project = @user.projects.create!(name: "Site", client: @client)
    @user.time_entries.create!(project: project, started_at: Time.utc(2026, 11, 10, 12), ended_at: Time.utc(2026, 11, 10, 14))

    travel_to Time.utc(2026, 12, 1, 12) do
      get reports_path(period: "last_month")
      assert_response :success
      assert_select "#report-expenses-title"

      get reports_path(period: "last_month", group_by: "project")
      assert_response :success
      assert_select ".report-summary__expenses"
    end
  end

  test "o relatório do mês corrente mostra a prévia da regra" do
    @client.recurring_expenses.create!(user: @user, description: "Hosting", amount: "10", currency: "EUR", generated_through: Date.new(2026, 11, 30))

    travel_to Time.utc(2026, 12, 1, 12) do
      get reports_path
      assert_response :success
      assert_select ".report-expenses__scheduled"
    end
  end

  test "corrigir o valor volta pro relatório de origem" do
    get edit_expense_path(@expense, return_to: "/reports?period=last_month")
    assert_response :success

    patch expense_path(@expense), params: { return_to: "/reports?period=last_month", expense: { description: "Claude", amount: "92,50" } }

    assert_redirected_to "/reports?period=last_month"
    assert_equal 9250, @expense.reload.amount_cents
  end

  test "return_to fora do relatório cai no relatório padrão" do
    patch expense_path(@expense), params: { return_to: "https://evil.example", expense: { amount: "1" } }

    assert_redirected_to reports_path
  end

  test "despesa de outra conta é 404 (Q23)" do
    other = create_other_expense

    get edit_expense_path(other)
    assert_response :not_found
  end

  test "JSON expõe escalares e a cotação como string" do
    token = @user.access_tokens.create!(permission: "read")

    get expenses_path, headers: { "Authorization" => "Bearer #{token.token}" }, as: :json
    assert_response :success

    expense = response.parsed_body.sole
    assert_equal 9179, expense["amount_cents"]
    assert_equal "EUR", expense["currency"]
    assert_equal "0.91794", expense["exchange_rate"]
  end

  private
    def create_other_expense
      other = User.create!(email: "alheio@example.com")
      client = other.clients.create!(name: "Outro", currency: "EUR")
      other.expenses.create!(client: client, description: "X", spent_on: Date.new(2026, 11, 30), amount_cents: 1)
    end
end
