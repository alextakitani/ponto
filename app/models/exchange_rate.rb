require "net/http"

# Cotação de câmbio pras despesas recorrentes (Q81): a taxa de referência do BCE via
# Frankfurter (sem chave). Só o par de moedas e a data saem daqui — nenhum dado do
# usuário. Num fim de semana/feriado o serviço devolve o último dia útil anterior.
#
# Qualquer falha (rede, HTTP, JSON) vira nil: a despesa nasce PENDENTE e o job tenta
# de novo na próxima hora (ver RecurringExpensesJob).
module ExchangeRate
  extend self

  ENDPOINT = "https://api.frankfurter.dev/v1/%<date>s?base=%<from>s&symbols=%<to>s"

  def fetch(from:, to:, on:)
    uri = URI(format(ENDPOINT, date: on.iso8601, from: from, to: to))
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 5) do |http|
      http.get(uri.request_uri)
    end
    parse(response.body, to: to) if response.is_a?(Net::HTTPSuccess)
  rescue StandardError
    nil
  end

  # Pra ESTIMATIVA na tela (despesa ainda não gerada): mesma cotação, cacheada por
  # dia — o relatório não refaz HTTP a cada render.
  def cached_fetch(from:, to:, on:)
    Rails.cache.fetch([ "exchange_rate", from, to, on.iso8601 ], expires_in: 6.hours, skip_nil: true) do
      fetch(from: from, to: to, on: on)
    end
  end

  # Taxa positiva do corpo JSON, em BigDecimal (nunca Float); nil se ausente/inválida.
  def parse(body, to:)
    rate = JSON.parse(body.to_s, decimal_class: BigDecimal).dig("rates", to)
    BigDecimal(rate.to_s) if rate.is_a?(Numeric) && rate.positive? # inteiro ("rates":{"JPY":154}) também
  rescue JSON::ParserError
    nil
  end

  # cents em `from` × taxa → cents em `to`, arredondando no centavo (HALF_UP — Q11).
  def convert(cents, from:, to:, rate:)
    Money.from_amount(Money.new(cents, from).amount * rate, to).cents
  end
end
