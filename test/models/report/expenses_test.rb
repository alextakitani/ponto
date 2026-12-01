require "test_helper"

# Despesas repassadas no relatório (Q81): entram no dinheiro (totais, previsão,
# export), nunca no tempo; só o filtro de cliente as mantém.
class Report::ExpensesTest < ActiveSupport::TestCase
  setup do
    @user = create_user(email: "dono@example.com")
    @client = @user.clients.create!(name: "Acme", currency: "EUR", rate: 100)
    @project = @user.projects.create!(name: "Site", client: @client)
    @user.time_entries.create!(project: @project, started_at: Time.utc(2026, 11, 10, 12), ended_at: Time.utc(2026, 11, 10, 14)) # 2h × € 100
    @expense = @user.expenses.create!(client: @client, description: "Claude", spent_on: Date.new(2026, 11, 30),
      amount_cents: 9179, source_amount_cents: 10000, source_currency: "USD", exchange_rate: "0.91794")
  end

  def report(filters: Report::Filters.none)
    period = Report::Period.new(preset: "month", today: Date.new(2026, 11, 15), time_zone: @user.time_zone)
    Report.new(user: @user, period: period, filters: filters)
  end

  test "soma no dinheiro, não no tempo" do
    totals = report.totals

    assert_equal({ "EUR" => 20000 + 9179 }, totals.amounts)
    assert_equal 2.hours.to_i, totals.duration_seconds
    assert_equal 1, report.rows.size
  end

  test "despesa pendente conta zero" do
    @expense.update!(amount_cents: nil)

    assert_equal({ "EUR" => 20000 }, report.totals.amounts)
  end

  test "filtro de cliente mantém; projeto, tag, descrição e não-faturável escondem" do
    assert_equal [ @expense ], report(filters: Report::Filters.new(client_ids: [ @client.id ])).expenses
    assert_empty report(filters: Report::Filters.new(client_ids: [ Report::Filters::NONE ])).expenses
    assert_empty report(filters: Report::Filters.new(project_ids: [ @project.id ])).expenses
    assert_empty report(filters: Report::Filters.new(description: "Claude")).expenses
    assert_empty report(filters: Report::Filters.new(billable: false)).expenses
    assert_equal [ @expense ], report(filters: Report::Filters.new(billable: true)).expenses
  end

  test "export: uma linha por despesa, e a coluna Valor soma o total da tela" do
    report = report()
    matrix = Report::Export.new(report).rows_matrix

    assert_equal 2, matrix.size
    expense_line = matrix.last
    assert_equal [ "", "Acme", "Claude" ], expense_line.first(3)
    assert_equal Date.new(2026, 11, 30), expense_line[6]
    assert_in_delta report.totals.amounts["EUR"] / 100.0, matrix.sum { |row| row[13].to_f }, 0.001
  end

  test "mês só com despesa (sem horas) ainda tem total" do
    TimeEntry.delete_all

    assert_equal({ "EUR" => 9179 }, report.totals.amounts)
  end

  test "previsão soma a despesa sem projetá-la" do
    @expense.update!(spent_on: Date.new(2026, 11, 3))

    travel_to(Time.utc(2026, 11, 10, 15)) do
      with = report
      without = Report::Forecast.build(rows: with.rows, period: with.period,
        today: Date.new(2026, 11, 10), time_zone: ActiveSupport::TimeZone[@user.time_zone])

      assert_equal without.amounts["EUR"] + 9179, with.forecast.amounts["EUR"]
    end
  end

  test "prévia da regra fica fora dos totais e do export" do
    @client.recurring_expenses.create!(user: @user, description: "Claude", amount: "50", currency: "EUR", generated_through: Date.new(2026, 10, 31))

    travel_to(Time.utc(2026, 11, 10, 15)) do
      report = report()

      assert_equal [ 5000 ], report.scheduled_expenses.map(&:amount_cents)
      assert_equal({ "EUR" => 20000 + 9179 }, report.totals.amounts)
      assert_equal 2, Report::Export.new(report).rows_matrix.size
    end
  end
end
