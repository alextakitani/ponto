# Montagem do PORO Report a partir dos params da URL (Fatia 5.1, extraído do
# ReportsController). Compartilhado com os controllers que editam/excluem/dividem
# TimeEntry a partir da tela de Relatórios (TimeEntriesController,
# TimeEntries::SplitsController): essas ações precisam RECARREGAR o relatório
# inteiro (métricas/donut/barras/tabela) preservando o recorte atual (período,
# filtros, rounding, group_by) — não só re-renderizar a linha editada, senão os
# totais do topo dessincronizam do que a tabela mostra.
module ReportData
  extend ActiveSupport::Concern

  private
    # Contexto report (Fatia 5.3): os forms/botões da tabela Detailed mandam este
    # hidden marcando de onde a ação veio (`report_context_params` no helper), pra
    # TimeEntriesController/TimeEntries::SplitsController saberem que devem
    # recarregar o `report_body` inteiro em vez do stream normal do tracker.
    def report_context?
      params[:report_context].present?
    end

    # Monta @period/@report iguais ao ReportsController#index, pro template
    # `report_body` recarregar métricas+donut+barras+tabela no MESMO recorte que o
    # usuário estava vendo.
    def load_report_body
      @period = build_period
      @report = build_report
    end

    # Monta o PORO Report dos params (compartilhado por index/export e pelas ações
    # de TimeEntry disparadas a partir do relatório — mesmo recorte).
    def build_report
      Report.new(
        user: Current.user,
        period: @period,
        filters: build_filters,
        group_by: group_by_params,
        rounding: build_rounding
      )
    end

    # Período (Q53): preset + navegação por setas. A seta manda `nav=prev|next` sobre o
    # período corrente; o controller resolve o passo (o Period sabe o tamanho). Custom
    # carrega `from`/`to`. Bordas SEMPRE no fuso do user (Q23b) — passado ao Period.
    def build_period
      period = Report::Period.new(
        preset: params[:period].presence || Report::Period::DEFAULT_PRESET,
        from: parse_date(params[:from]),
        to: parse_date(params[:to]),
        today: today_in_zone,
        time_zone: Current.user.time_zone
      )

      case params[:nav]
      when "prev" then period.previous
      when "next" then period.next
      else period
      end
    end

    def build_filters
      Report::Filters.new(
        client_ids: Array(params[:client_ids]),
        project_ids: Array(params[:project_ids]),
        task_ids: Array(params[:task_ids]),
        tag_ids: Array(params[:tag_ids]),
        billable: billable_param,
        description: params[:description]
      )
    end

    # Rounding (Q56): OFF por padrão. `rounding=on` liga; block/direction opcionais.
    def build_rounding
      return Report::Rounding.off unless params[:rounding] == "on"

      Report::Rounding.new(
        block: params[:rounding_block].presence || Report::Rounding::DEFAULT_BLOCK,
        direction: params[:rounding_direction].presence || Report::Rounding::DEFAULT_DIRECTION
      )
    end

    # group_by: 1-2 níveis (Q21). Dois selects escalares (nível 1 = group_by, nível 2 =
    # group_by_2) montam a lista aninhada — evita o conflito de escalar+array no mesmo
    # nome de param. Vazio → sem agrupamento; nível 2 sem nível 1 é ignorado.
    def group_by_params
      [ params[:group_by], params[:group_by_2] ]
        .map(&:to_s).reject(&:blank?).uniq.first(2)
    end

    # billable: "true"/"false"/vazio → true/false/nil (todos).
    def billable_param
      case params[:billable]
      when "true"  then true
      when "false" then false
      end
    end

    def report_filter_options
      Report::FilterOptions.new(@report)
    end

    def parse_date(value)
      Date.iso8601(value.to_s)
    rescue ArgumentError
      nil
    end

    def today_in_zone
      zone = ActiveSupport::TimeZone[Current.user.time_zone] || Time.zone
      Time.current.in_time_zone(zone).to_date
    end
end
