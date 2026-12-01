require "test_helper"

# Só a parte pura (parse/convert) — a chamada HTTP é fina e a suíte não usa stub.
class ExchangeRateTest < ActiveSupport::TestCase
  test "lê a taxa do JSON do Frankfurter como BigDecimal" do
    body = '{"amount":1.0,"base":"USD","date":"2026-11-27","rates":{"EUR":0.91266}}'

    assert_equal BigDecimal("0.91266"), ExchangeRate.parse(body, to: "EUR")
  end

  test "taxa inteira no JSON também vale" do
    assert_equal BigDecimal("154"), ExchangeRate.parse('{"rates":{"JPY":154}}', to: "JPY")
  end

  test "corpo inválido ou sem a moeda vira nil" do
    assert_nil ExchangeRate.parse("<html>", to: "EUR")
    assert_nil ExchangeRate.parse('{"rates":{}}', to: "EUR")
  end

  test "converte cents arredondando no centavo (HALF_UP)" do
    assert_equal 9127, ExchangeRate.convert(10000, from: "USD", to: "EUR", rate: BigDecimal("0.91266"))
    assert_equal 55593, ExchangeRate.convert(10000, from: "USD", to: "BRL", rate: BigDecimal("5.5593"))
  end
end
