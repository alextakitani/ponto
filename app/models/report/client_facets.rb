class Report
  # Clientes do filtro rápido da tela, com as horas de cada um. Ignora o próprio filtro
  # de cliente (senão marcar um sumiria com os outros) mas respeita período e demais
  # filtros. Cliente marcado sem nada no período continua listado, pra dar pra desmarcar.
  class ClientFacets
    Facet = Struct.new(:id, :label, :duration_seconds, :share, :selected, keyword_init: true)

    attr_reader :total_seconds

    def initialize(report)
      @selected_ids = report.filters.client_ids
      @user = report.user
      @report = @selected_ids.empty? ? report : Report.new(
        user: report.user,
        period: report.period,
        filters: report.filters.without_clients,
        rounding: report.rounding
      )
      @total_seconds = @report.totals.duration_seconds
    end

    # Ordem alfabética, "(sem cliente)" no fim: a posição não muda entre períodos.
    def to_a
      @to_a ||= begin
        facets = clients.sort_by(&:name_normalized).map { |client| build(client.id.to_s, client.name) }
        facets << build(Filters::NONE, I18n.t("reports.empty_group_labels.client")) if none?
        facets
      end
    end

    # Com uma opção só e nada marcado não há o que filtrar.
    def any?
      to_a.many? || @selected_ids.any?
    end

    private
      def clients
        with_time = @report.rows.filter_map(&:client)
        with_expenses = @report.expenses.map(&:client) +
          @report.scheduled_expenses.map { |item| item.recurring_expense.client }
        selected = @selected_ids.any? ? @user.clients.where(id: @selected_ids - [ Filters::NONE ]) : []

        (with_time + with_expenses + selected.to_a).uniq(&:id)
      end

      def none?
        seconds_by_id.key?(Filters::NONE) || @selected_ids.include?(Filters::NONE)
      end

      def seconds_by_id
        @seconds_by_id ||= @report.rows
          .group_by { |row| row.client&.id&.to_s || Filters::NONE }
          .transform_values { |rows| rows.sum(&:duration_seconds) }
      end

      def build(id, label)
        seconds = seconds_by_id.fetch(id, 0)
        Facet.new(
          id: id,
          label: label,
          duration_seconds: seconds,
          share: total_seconds.zero? ? 0 : (seconds * 100.0 / total_seconds).round(1),
          selected: @selected_ids.include?(id)
        )
      end
  end
end
