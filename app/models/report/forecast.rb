class Report
  # Previsão de fechamento do período (27/07/2026). Quando o período está EM ABERTO
  # (contém hoje), projeta o valor que o período deve atingir no fim, a partir do
  # ritmo do próprio usuário dentro daquele mesmo recorte.
  #
  # NÃO faz query: deriva tudo das `rows` que o Report já materializou — então herda
  # de graça os filtros (Q54), o rounding (Q56) e o isolamento por user (Q23).
  #
  # ⚠️ Q43 intacta: projeta POR MOEDA e nunca soma moedas diferentes. `amounts` sai no
  # mesmo formato de `Totals#amounts` (Hash currency => cents), então a view reusa o
  # helper `report_amounts` sem mudança.
  class Forecast
    attr_reader :amounts, :remaining_workdays, :average_seconds

    # Devolve nil quando a previsão não se aplica — a view checa presença. Três razões
    # pra não existir: período fechado (mês/ano passado não se prevê), nenhum dia útil
    # pela frente (previsão = realizado, só ruído), ou nenhum registro no período
    # (média zero não prevê nada).
    def self.build(rows:, period:, today:, time_zone:)
      return nil unless period.first_date <= today && today <= period.last_date

      remaining = workdays_between(today + 1, period.last_date)
      return nil if remaining.zero?

      days_tracked = rows.map(&:date).uniq.size
      return nil if days_tracked.zero?

      new(rows: rows, remaining_workdays: remaining, days_tracked: days_tracked)
    end

    # Dias seg–sex no intervalo (feriados são desconhecidos pelo app — a legenda
    # enquadra o número como estimativa).
    def self.workdays_between(first_date, last_date)
      return 0 if last_date < first_date

      (first_date..last_date).count { |date| (1..5).cover?(date.wday) }
    end

    def initialize(rows:, remaining_workdays:, days_tracked:)
      @remaining_workdays = remaining_workdays
      # Denominador = dias COM REGISTRO, não dias decorridos: um mês com folgas não
      # deprime a média pra baixo do ritmo real de trabalho.
      @average_seconds = rows.sum(&:duration_seconds) / days_tracked
      @amounts = project_amounts(rows)
    end

    # Valores fixos (despesas repassadas — Q81) somados por moeda, sem projeção.
    def add_fixed(amounts)
      amounts.each { |currency, cents| @amounts[currency] = @amounts.fetch(currency, 0) + cents }
    end

    # Segundos que a projeção assume que ainda serão trabalhados no período.
    def projected_seconds
      average_seconds * remaining_workdays
    end

    private
      # Realizado + projetado, por moeda.
      #
      # ⚠️ O denominador da rate média é a duração TOTAL da moeda, não a faturável.
      # É o que faz a projeção herdar a proporção faturável/não-faturável do período:
      # quem trabalhou 16h e faturou só 8h rende € 50 por hora TRABALHADA, e as horas
      # futuras (que também virão misturadas) devem ser projetadas nessa taxa efetiva.
      # Dividir por billable_seconds recuperaria a rate nominal (€ 100/h) e projetaria
      # todas as horas futuras como faturáveis — superestimando.
      def project_amounts(rows)
        by_currency = rows.group_by(&:currency)

        by_currency.each_with_object({}) do |(currency, currency_rows), result|
          earned_cents = currency_rows.sum(&:amount_cents)
          next unless earned_cents.positive?

          result[currency] = earned_cents + projected_cents(currency_rows, earned_cents)
        end
      end

      # Centavo com ROUND_HALF_UP, como em Row#amount_cents (Q11).
      def projected_cents(currency_rows, earned_cents)
        worked_seconds = currency_rows.sum(&:duration_seconds)
        return 0 unless worked_seconds.positive?

        Cents.div_half_up(earned_cents * projected_seconds, worked_seconds)
      end
  end
end
