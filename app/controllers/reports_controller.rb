# Relatórios (Fatia 5.1) — o entregável principal. Controller FINO: traduz os params
# da URL nos value objects do Report (Period/Filters/Rounding) e monta o PORO, que faz
# todo o trabalho pesado (STYLE.md — modelo rico, sem service layer). Uma tela única;
# tudo viaja na URL (pra 5.2 herdar no export e pro link ser compartilhável).
#
# A montagem do Report (build_period/build_report/build_filters/...) mora no concern
# `ReportData` — é reusada pelas ações de TimeEntry (editar/excluir/dividir) quando
# disparadas A PARTIR do relatório, pra recarregar a tela inteira no mesmo recorte.
class ReportsController < ApplicationController
  layout "app"
  include ReportData

  def index
    authorize! Report, to: :index?

    @period = build_period
    @report = build_report
    # Opções de filtro/dimensão = o que EXISTE no período (Q54) — derivadas do próprio
    # relatório (rows já materializadas) pra não abrir query nova.
    @filter_options = report_filter_options
  end

  # Export (Fatia 5.2) — o ENTREGÁVEL PRINCIPAL. Mesmo recorte da tela (período/filtros
  # herdados da URL — Q58); o formato (.xlsx/.csv) vem da extensão. Uma matriz alimenta
  # os dois (Report::Export — Q20). send_data com o período no filename pra virar anexo.
  def export
    authorize! Report, to: :index?

    @period = build_period
    exporter = Report::Export.new(build_report)

    I18n.with_locale(resolve_export_locale) do
      respond_to do |format|
        format.xlsx do
          send_data exporter.to_xlsx,
            type: Mime[:xlsx], filename: export_filename("xlsx")
        end
        format.csv do
          send_data exporter.to_csv,
            type: "text/csv", filename: export_filename("csv")
        end
      end
    end
  end

  private
    # Nome do anexo com o período (ex.: ponto-relatorio-2026-07.xlsx). Mês → AAAA-MM;
    # qualquer outra janela → intervalo AAAA-MM-DD_AAAA-MM-DD (legível na fatura).
    def export_filename(extension)
      "ponto-#{I18n.t("reports.export.filename_prefix")}-#{export_period_slug}.#{extension}"
    end

    def resolve_export_locale
      export_locale_from_params || Current.user.export_locale.presence || I18n.locale
    end

    def export_locale_from_params
      params[:export_locale].to_s.presence_in(User::LOCALES)
    end

    def export_period_slug
      if @period.preset.in?(%w[month last_month]) && !@period.custom?
        @period.first_date.strftime("%Y-%m")
      elsif @period.first_date == @period.last_date
        @period.first_date.iso8601
      else
        "#{@period.first_date.iso8601}_#{@period.last_date.iso8601}"
      end
    end
end
