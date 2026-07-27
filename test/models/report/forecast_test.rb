require "test_helper"

# Lógica NOSSA do Report::Forecast (27/07/2026): projeção do fechamento do período
# a partir do ritmo do próprio usuário. Testamos as três razões de não existir
# (período fechado / sem dias úteis / sem registro), a média sobre dias COM registro,
# a contagem de dias úteis e a projeção POR MOEDA (Q43 — nunca soma moedas).
class Report::ForecastTest < ActiveSupport::TestCase
  setup do
    @user = create_user(email: "dono@example.com")
    @user.update!(time_zone: "America/Sao_Paulo")
    @zone = ActiveSupport::TimeZone["America/Sao_Paulo"]
  end

  # Row a partir de um entry real (rounding OFF), como nos outros testes do Report.
  def row(started:, ended:, project: nil, billable: nil)
    attrs = { started_at: started, ended_at: ended }
    attrs[:project] = project if project
    attrs[:billable] = billable unless billable.nil?
    entry = @user.time_entries.create!(**attrs)
    Report::Row.new(entry, rounding: Report::Rounding.off, time_zone: @zone)
  end

  def period(preset: "month", today: Date.new(2026, 7, 22))
    Report::Period.new(preset: preset, today: today, time_zone: "America/Sao_Paulo")
  end

  def build(rows, period:, today:)
    Report::Forecast.build(rows: rows, period: period, today: today, time_zone: @zone)
  end

  # Projeto com rate pra gerar amount faturável (rate em cents/hora).
  def project_with_rate(name:, rate_cents:, currency: "EUR")
    client = @user.clients.create!(name: "#{name} Ltda", rate_cents: rate_cents, currency: currency)
    @user.projects.create!(name: name, client: client)
  end

  test "período fechado (mês passado) não tem previsão" do
    past = period(preset: "last_month", today: Date.new(2026, 7, 22))
    r = row(started: Time.utc(2026, 6, 10, 12, 0), ended: Time.utc(2026, 6, 10, 16, 0))

    assert_nil build([ r ], period: past, today: Date.new(2026, 7, 22))
  end

  test "sem dias úteis restantes não tem previsão" do
    # 31/07/2026 é uma sexta — depois dela só sáb/dom até o fim do mês.
    today = Date.new(2026, 7, 31)
    r = row(started: Time.utc(2026, 7, 10, 12, 0), ended: Time.utc(2026, 7, 10, 16, 0))

    assert_nil build([ r ], period: period(today: today), today: today)
  end

  test "período em aberto sem nenhum registro não tem previsão" do
    today = Date.new(2026, 7, 22)

    assert_nil build([], period: period(today: today), today: today)
  end

  test "média usa dias COM REGISTRO, não dias decorridos" do
    today = Date.new(2026, 7, 22)
    # 12h em 2 dias distintos → média 6h/dia (não 12h ÷ 22 dias decorridos).
    rows = [
      row(started: Time.utc(2026, 7, 10, 12, 0), ended: Time.utc(2026, 7, 10, 20, 0)), # 8h
      row(started: Time.utc(2026, 7, 13, 12, 0), ended: Time.utc(2026, 7, 13, 16, 0))  # 4h
    ]

    forecast = build(rows, period: period(today: today), today: today)

    assert_equal 6.hours.to_i, forecast.average_seconds
  end

  test "dias úteis restantes contam seg–sex a partir de amanhã" do
    today = Date.new(2026, 7, 22) # quarta
    r = row(started: Time.utc(2026, 7, 10, 12, 0), ended: Time.utc(2026, 7, 10, 16, 0))

    forecast = build([ r ], period: period(today: today), today: today)

    # 23,24 (qui,sex) · 27–31 (seg–sex) = 7 dias úteis. Sábados/domingos fora.
    assert_equal 7, forecast.remaining_workdays
  end

  test "moeda única: previsto = realizado + horas projetadas na rate média" do
    today = Date.new(2026, 7, 22)
    project = project_with_rate(name: "Kube", rate_cents: 10_000) # € 100,00/h
    rows = [
      row(started: Time.utc(2026, 7, 10, 12, 0), ended: Time.utc(2026, 7, 10, 20, 0), project: project), # 8h
      row(started: Time.utc(2026, 7, 13, 12, 0), ended: Time.utc(2026, 7, 13, 16, 0), project: project)  # 4h
    ]

    forecast = build(rows, period: period(today: today), today: today)

    # Realizado: 12h × € 100 = € 1.200. Média 6h/dia × 7 dias úteis = 42h × € 100 = € 4.200.
    assert_equal 6.hours.to_i * 7, forecast.projected_seconds
    assert_equal({ "EUR" => 540_000 }, forecast.amounts)
  end

  test "mix de moedas projeta subtotais separados, sem nunca somar (Q43)" do
    today = Date.new(2026, 7, 22)
    euro = project_with_rate(name: "Kube", rate_cents: 10_000, currency: "EUR")
    real = project_with_rate(name: "Local", rate_cents: 20_000, currency: "BRL")
    rows = [
      row(started: Time.utc(2026, 7, 10, 12, 0), ended: Time.utc(2026, 7, 10, 20, 0), project: euro), # 8h EUR
      row(started: Time.utc(2026, 7, 13, 12, 0), ended: Time.utc(2026, 7, 13, 16, 0), project: real)  # 4h BRL
    ]

    forecast = build(rows, period: period(today: today), today: today)

    assert_equal %w[BRL EUR].sort, forecast.amounts.keys.sort
    # Cada moeda projeta na PRÓPRIA rate média, sobre as mesmas horas projetadas (42h):
    # EUR: € 800 + 42h × € 100 = € 5.000 · BRL: R$ 800 + 42h × R$ 200 = R$ 9.200
    assert_equal 500_000, forecast.amounts["EUR"]
    assert_equal 920_000, forecast.amounts["BRL"]
  end

  test "horas não-faturáveis contam na média mas diluem a rate média" do
    today = Date.new(2026, 7, 22)
    project = project_with_rate(name: "Kube", rate_cents: 10_000) # € 100,00/h
    rows = [
      row(started: Time.utc(2026, 7, 10, 12, 0), ended: Time.utc(2026, 7, 10, 20, 0), project: project), # 8h faturável
      row(started: Time.utc(2026, 7, 13, 12, 0), ended: Time.utc(2026, 7, 13, 20, 0), project: project,
          billable: false)                                                                               # 8h NÃO faturável
    ]

    forecast = build(rows, period: period(today: today), today: today)

    # Média inclui as horas não-faturáveis: 16h ÷ 2 dias = 8h/dia.
    assert_equal 8.hours.to_i, forecast.average_seconds
    # A rate EFETIVA dilui: € 800 ÷ 16h trabalhadas = € 50/h (não os € 100 nominais).
    # Projetado: 8h/dia × 7 dias = 56h × € 50 = € 2.800 + € 800 realizado = € 3.600.
    # Se dividisse por horas faturáveis daria € 6.400 — superestimando, pois assumiria
    # que 100% das horas futuras serão faturáveis.
    assert_equal 360_000, forecast.amounts["EUR"]
  end

  test "moeda 100% não-faturável fica fora dos amounts (nada a prever)" do
    today = Date.new(2026, 7, 22)
    project = project_with_rate(name: "Kube", rate_cents: 10_000)
    rows = [
      row(started: Time.utc(2026, 7, 10, 12, 0), ended: Time.utc(2026, 7, 10, 20, 0), project: project,
          billable: false)
    ]

    forecast = build(rows, period: period(today: today), today: today)

    # Horas contam na média, mas sem nada faturado não há rate a projetar.
    assert_equal 8.hours.to_i, forecast.average_seconds
    assert_empty forecast.amounts
  end
end
