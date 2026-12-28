# CRUD de TimeEntry (Fatia 3.1). Controller fino: escopo por Current.user via
# `authorized_scope`, autorização via policy e lógica de start/stop mantida FORA
# daqui no `TimersController`.
#
# Editar/excluir entry a partir do RELATÓRIO (Fatia 5.3): as mesmas ações servem os
# dois contextos (tracker e report). O contexto viaja num hidden `report_context=1`
# nos forms/botões da tabela Detailed, junto com o recorte (`ReportData#build_period`
# etc. leem os MESMOS nomes de params que a URL do relatório usa). Quando presente,
# a resposta troca de alvo: em vez de `tracker_entries`/`timer_bar`, substitui
# `report_body` inteiro (métricas+donut+barras+tabela) — os totais do topo precisam
# sempre bater com o que a tabela mostra, então um replace parcial (só a linha) não
# basta. `include ReportData` dá a montagem do Report pro `report_body`.
class TimeEntriesController < ApplicationController
  layout "app"
  include TrackerData
  include ReportData
  include EntryTags

  before_action :set_time_entry, only: %i[show edit update destroy]

  def index
    authorize! TimeEntry, to: :index?
    # Paginado (Q73): sem LIMIT, um histórico grande puxava o array inteiro + um
    # N+1 de taggings de milhares de ids numa request só. `?page=`/`?limit=` no JSON.
    relation = authorized_scope(TimeEntry.all).includes(:tags).order(started_at: :desc, id: :desc)

    respond_to do |format|
      format.html { redirect_to home_path }
      format.json do
        # `?running=true`: só os timers em andamento (até um por cliente — Q82).
        relation = relation.running if params[:running] == "true"
        relation = apply_time_entry_range(relation) or return
        @time_entries = paginate_json(relation)
        render :index
      end
    end
  end

  def edit
    # Monta @period/@report (mesmo sem mudar os totais) só pra o partial da linha
    # reemitir o recorte atual nos hidden fields do form (Salvar/Cancelar).
    load_report_body if report_context?

    respond_to do |format|
      # Editar a partir da tabela Detailed (Fatia 5.3): a linha vira um form inline,
      # mesmo padrão do "Renomear" de Task (link GET + turbo_stream: true). No
      # tracker a edição inline usa Turbo FRAME (dom_id do time_entry, HTML) — o
      # `format.turbo_stream` só pode ser REGISTRADO no contexto report: um bloco
      # sem `render` explícito ainda conta como "formato aceito" pro Rails, então
      # condicionar só o CONTEÚDO do bloco (em vez da chamada) quebrava o tracker
      # com 406 (o Accept do frame também inclui turbo-stream).
      format.turbo_stream { render "time_entries/report_edit" } if report_context?
      format.html
    end
  end

  def show
    # Cancelar a edição inline do report: repõe o corpo inteiro no estado normal
    # (os dados não mudaram — só a UI volta a ler). Recarrega via `report_body`
    # (mesmo alvo do update/destroy) em vez de reconstruir só a Row: evita
    # duplicar a lógica de rounding/time_zone do Report pra montar uma Row avulsa.
    load_report_body if report_context?

    respond_to do |format|
      format.html do
        if turbo_frame_request?
          # Render isolado da linha (ex.: Cancelar da edição do TRACKER): fora do
          # grupo do dia não há overlapping_ids calculado — consulta a sobreposição
          # DESTA entry direto (exists?, barato), senão o badge sumia com o
          # conflito de pé.
          overlapping = @time_entry.overlapping_entries.exists? ? Set[@time_entry.id] : Set.new
          render partial: "time_entries/frame",
                 locals: { time_entry: @time_entry, overlapping_ids: overlapping },
                 layout: false
        end
      end
      # Ver comentário do `edit`: o formato só pode ser REGISTRADO no contexto
      # report, senão um GET do tracker (que também aceita turbo-stream) cairia
      # aqui sem `render` e devolveria 406.
      format.turbo_stream { render "time_entries/report_reload" } if report_context?
      format.json { render :show }
    end
  end

  def create
    authorize! TimeEntry, to: :create?
    @time_entry = authorized_scope(TimeEntry.all).new

    if save_entry_with_tags(@time_entry, time_entry_create_params)
      load_tracker_day_groups
      @manual_entry = TimeEntry.new
      respond_to do |format|
        format.turbo_stream { render :create, status: :created }
        format.html { redirect_to home_path(page: tracker_page_param), notice: t("time_entries.create.created") }
        format.json { render :show, status: :created }
      end
    else
      @manual_entry = @time_entry
      load_tracker_day_groups
      respond_to do |format|
        format.turbo_stream { render :create, status: :unprocessable_entity }
        format.html { redirect_to home_path(page: tracker_page_param), alert: @time_entry.errors.full_messages.to_sentence }
        format.json { render_errors(@time_entry) }
      end
    end
  end

  def update
    if save_entry_with_tags(@time_entry, time_entry_update_params)
      respond_to do |format|
        format.turbo_stream do
          if report_context?
            # Report (Fatia 5.3): recarrega o relatório INTEIRO no mesmo recorte —
            # os totais do topo têm que bater com a tabela (ver `report_body`).
            load_report_body
            render "time_entries/report_reload"
          else
            load_tracker_day_groups
            # A barra do timer precisa re-renderizar quando a entry EDITADA é a que
            # está rodando (mudou projeto/tag/started_at) — senão a lista atualiza
            # mas a barra fica com o conteúdo velho (bug do print). Só nesse caso:
            # editar uma entry PARADA não mexe na barra. Mesmo racional do destroy.
            @timer_bar_stale = @time_entry.ended_at.nil?
            render :update
          end
        end
        format.html do
          if turbo_frame_request?
            render partial: "time_entries/frame", locals: { time_entry: @time_entry }, layout: false
          else
            redirect_to home_path(page: tracker_page_param), notice: t("time_entries.update.updated")
          end
        end
        format.json { render :show }
      end
    else
      load_report_body if report_context?

      respond_to do |format|
        # Erro de validação no CONTEXTO REPORT: turbo_stream troca a linha pelo form
        # com os erros (mesmo padrão do `edit`/`report_edit`). O tracker edita a
        # entry via Turbo FRAME — mesmo mandando Accept turbo-stream, sem este
        # branch condicional o Rails cairia aqui também e quebraria o frame.
        format.turbo_stream { render "time_entries/report_edit", status: :unprocessable_entity } if report_context?
        format.html { render :edit, status: :unprocessable_entity }
        format.json { render_errors(@time_entry) }
      end
    end
  end

  def destroy
    # A barra do timer só muda se a entry deletada era a RODANDO — deletar entry
    # parada não pode reescrever a barra (o rewrite re-anima o conteúdo e apaga o
    # que o usuário tiver digitado no form ocioso). Só importa fora do report (que
    # nem mostra a barra).
    @timer_bar_stale = @time_entry.ended_at.nil?
    @time_entry.destroy

    respond_to do |format|
      format.turbo_stream do
        if report_context?
          load_report_body
          render "time_entries/report_reload"
        else
          load_tracker_day_groups
          render :destroy
        end
      end
      format.html { redirect_to home_path(page: tracker_page_param), notice: t("time_entries.destroy.destroyed") }
      format.json { head :no_content }
    end
  end

  private
    # Filtro opcional por intervalo no GET /time_entries JSON (só JSON). `since` e
    # `until` são ISO 8601 combináveis; filtram por `started_at` no SQL (via scopes),
    # ANTES da paginação — então o X-Total-Count já reflete a janela. `until` é fim
    # EXCLUSIVO. Valor não-parseável → 400 `{error:}` (formato de erro da API): um
    # since/until malformado é bug do cliente, melhor falhar visível que devolver a
    # janela errada em silêncio. Sem os params, a relação passa intacta.
    # Retorna a relation, ou nil após já ter renderizado o 400 (o index dá `return`).
    def apply_time_entry_range(relation)
      if params[:since].present?
        since = parse_iso_timestamp(params[:since]) or return render_range_error(:since)
        relation = relation.started_since(since)
      end

      if params[:until].present?
        upto = parse_iso_timestamp(params[:until]) or return render_range_error(:until)
        relation = relation.started_before(upto)
      end

      relation
    end

    def parse_iso_timestamp(value)
      Time.iso8601(value)
    rescue ArgumentError
      nil
    end

    def render_range_error(param)
      render json: { error: "invalid #{param} timestamp" }, status: :bad_request
      nil
    end

    def set_time_entry
      @time_entry = authorized_scope(TimeEntry.all).find(params[:id])
      authorize! @time_entry
    end

    def time_entry_create_params
      attrs = params.require(:time_entry).permit(:project_id, :task_id, :description, :started_at, :ended_at, :billable, tag_ids: [], new_tag_names: [])
      # Início/fim vêm do datetime-local no FUSO do user (Q23b); convertê-los pra UTC
      # antes de gravar (o banco é UTC). Mesmo parse do update.
      attrs[:started_at] = parse_user_datetime(attrs[:started_at]) if attrs[:started_at].present?
      attrs[:ended_at] = parse_user_datetime(attrs[:ended_at]) if attrs[:ended_at].present?
      attrs
    end

    def time_entry_update_params
      attrs = params.require(:time_entry).permit(:project_id, :task_id, :description, :billable, :started_at, :ended_at, tag_ids: [], new_tag_names: [])
      # Q49(c): entry rodando só pode parar pelo stop; edição inline não carimba fim.
      attrs.delete(:ended_at) unless @time_entry.ended_at?
      attrs[:started_at] = parse_user_datetime(attrs[:started_at]) if attrs[:started_at].present?
      attrs[:ended_at] = parse_user_datetime(attrs[:ended_at]) if attrs[:ended_at].present?
      attrs
    end

    def render_errors(time_entry)
      render json: { errors: time_entry.errors.full_messages }, status: :unprocessable_entity
    end

    def parse_user_datetime(value)
      return value if value.match?(/[zZ]|[+-]\d{2}:\d{2}\z/)

      (ActiveSupport::TimeZone[Current.user.time_zone] || Time.zone).parse(value)
    end
end
