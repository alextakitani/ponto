# Edição em massa a partir da tabela Detailed do relatório. Ação sem verbo padrão
# sobre várias entries → resource singular próprio (STYLE.md): PATCH /time_entry_batch.
# Controller fino: a mecânica (escopo por user, tudo-ou-nada) vive no
# `TimeEntry::Batch`. Responde recarregando o relatório inteiro no MESMO recorte,
# como a edição inline (`ReportData` + `time_entries/report_reload`).
class TimeEntryBatchesController < ApplicationController
  include ReportData

  def update
    authorize! TimeEntry, to: :index?

    batch = TimeEntry::Batch.new(user: Current.user, ids: params[:ids], **batch_params)

    if batch.save
      flash.now[:notice] = t("reports.bulk.updated", count: batch.entries.size)
      status = :ok
    else
      flash.now[:alert] = batch.error
      status = :unprocessable_entity
    end

    load_report_body
    render "time_entries/report_reload", status: status
  end

  private
    def batch_params
      params.fetch(:batch, {})
        .permit(:billable, :project_id, :task_id, :replace_description, :description,
                add_tag_ids: [], remove_tag_ids: [])
        .to_h.symbolize_keys
    end
end
