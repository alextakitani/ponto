# Timer (Fatia 3.1). Toda a lógica de start/stop mora AQUI: `POST /timer` inicia,
# `DELETE /timer` para, e `GET /timer` sincroniza o estado real do user logado. No
# máximo um rodando por CLIENTE (Q82): o GET devolve o mais recente, e o DELETE exige
# `id` quando há mais de um — nunca adivinha qual parar.
class TimersController < ApplicationController
  include TrackerData
  include EntryTags

  def show
    @time_entry = running_timers.first
    @form_time_entry = TimeEntry.new

    respond_to do |format|
      format.html do
        if turbo_frame_request?
          render :show, layout: false
        else
          redirect_to home_path
        end
      end
      format.json { render :show }
    end
  end

  def create
    authorize! TimeEntry, to: :create?

    attrs = timer_params
    # Sem project_id enviado, a barra web usa o projeto padrão ativo do usuário.
    unless params.fetch(:timer, {}).key?(:project_id)
      attrs[:project_id] = Current.user.active_default_project&.id
    end
    attrs[:started_at] = Time.current
    @time_entry = authorized_scope(TimeEntry.all).new

    if save_entry_with_tags(@time_entry, attrs)
      load_tracker_day_groups
      respond_to do |format|
        format.turbo_stream { render :update, status: :created }
        format.html { redirect_to home_path(page: tracker_page_param), notice: t("timers.create.started") }
        format.json { render "time_entries/show", status: :created }
      end
    elsif @time_entry.errors.of_kind?(:base, :timer_running)
      render_timer_conflict
    else
      load_tracker_day_groups
      @form_time_entry = @time_entry
      respond_to do |format|
        format.turbo_stream { render :update, status: :unprocessable_entity }
        format.html { redirect_to home_path(page: tracker_page_param), alert: @time_entry.errors.full_messages.to_sentence }
        format.json { render_errors(@time_entry) }
      end
    end
  rescue ActiveRecord::RecordNotUnique
    render_timer_conflict
  end

  def destroy
    if params[:id].blank? && running_timers.many?
      render_ambiguous_stop
    elsif @time_entry = params[:id].present? ? running_timers.find_by(id: params[:id]) : running_timers.first
      @time_entry.stop_at(Time.current)
      deleted = @time_entry.destroyed?
      load_tracker_day_groups

      respond_to do |format|
        format.turbo_stream { render :update }
        format.html do
          redirect_to home_path(page: tracker_page_param), notice: deleted ? t("timers.destroy.discarded") : t("timers.destroy.stopped")
        end
        format.json do
          if deleted
            head :no_content
          else
            render "time_entries/show"
          end
        end
      end
    else
      respond_to do |format|
        format.turbo_stream { head :not_found }
        format.html { head :not_found }
        format.json { render json: { error: t("timers.destroy.not_found") }, status: :not_found }
      end
    end
  end

  private
    def timer_params
      params.fetch(:timer, {}).permit(:project_id, :task_id, :description, tag_ids: [], new_tag_names: [])
    end

    def render_timer_conflict
      render_conflict t("timers.create.already_running"), json: t("timers.create.already_running_json")
    end

    # Página velha (ou cliente da API) mandou parar sem dizer qual.
    def render_ambiguous_stop
      render_conflict t("timers.destroy.ambiguous"), json: t("timers.destroy.ambiguous_json")
    end

    def render_conflict(message, json:)
      flash.now[:alert] = message
      load_tracker_day_groups
      respond_to do |format|
        format.turbo_stream { render :update, status: :conflict }
        format.html { redirect_to home_path(page: tracker_page_param), alert: message }
        format.json { render json: { error: json }, status: :conflict }
      end
    end

    def render_errors(time_entry)
      render json: { errors: time_entry.errors.full_messages }, status: :unprocessable_entity
    end
end
