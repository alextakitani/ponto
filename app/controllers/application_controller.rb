class ApplicationController < ActionController::Base
  include Pagy::Method

  include Authentication
  include OnboardingGate
  include RequestForgeryProtection
  include ActionPolicy::Controller
  include SetLocale
  include TracksUsage

  # Contexto de autorização do Action Policy (Q40/Q41): a policy raciocina sobre
  # `Current.user`. Autorização negada -> 403 (HTML e JSON) — user comum NÃO vê
  # nada do que a policy protege (ex.: /admin).
  authorize :user, through: :current_user
  rescue_from ActionPolicy::Unauthorized, with: :deny_access

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  helper_method :running_timers, :command_palette_recent_time_entries, :pending_access_requests_count

  # Teto de paginação da API JSON: TODO endpoint de coleção é paginado (LIMIT/OFFSET
  # no SQL) — sem isso um histórico grande puxava o array inteiro (ex.: 3319 entries
  # + N+1 de taggings numa request só). `?limit=` sobrescreve o default até o teto;
  # acima disso o Pagy clampa via `client_limit` (ninguém reabre o buraco com limit=999999).
  JSON_PAGE_LIMIT_DEFAULT = 50
  JSON_PAGE_LIMIT_MAX = 100

  private
    # Pagina uma relação pra resposta JSON: aplica LIMIT/OFFSET no SQL via Pagy 43 e
    # expõe os metadados em HEADERS (o body segue array puro — não quebra clientes
    # que esperam array). O Pagy 43 lê `?page=`/`?limit=` do request sozinho; passar
    # `client_limit` liga o override por `?limit=` e clampa no teto de uma vez só.
    def paginate_json(relation, default_limit: JSON_PAGE_LIMIT_DEFAULT)
      pagy, records = pagy(:offset, relation, limit: default_limit, client_limit: JSON_PAGE_LIMIT_MAX)
      set_pagination_headers(pagy)
      records
    end

    def set_pagination_headers(pagy)
      response.headers["X-Total-Count"] = pagy.count.to_s
      response.headers["X-Total-Pages"] = pagy.pages.to_s
      response.headers["X-Page"] = pagy.page.to_s
      response.headers["X-Per-Page"] = pagy.limit.to_s
      response.headers["X-Next-Page"] = pagy.next.to_s if pagy.next
      response.headers["X-Prev-Page"] = pagy.previous.to_s if pagy.previous
    end

    # Timers rodando, o mais recente primeiro (no máximo um por cliente — Q82). Sem
    # memo: a barra e a palette renderizam DEPOIS do start/stop e leem o estado novo.
    def running_timers
      return TimeEntry.none unless Current.user

      authorized_scope(TimeEntry.all).running.includes(project: :client).order(started_at: :desc, id: :desc)
    end

    def command_palette_recent_time_entries
      return TimeEntry.none unless Current.user

      # Dedup por (descrição, projeto) — a mesma tarefa retomada várias vezes
      # aparecia repetida na lista (feedback do dono 07/07). Janela de 25 no SQL,
      # comprime em Ruby e corta em 5.
      @command_palette_recent_time_entries ||= authorized_scope(TimeEntry.all)
        .where.not(ended_at: nil)
        .includes(:project)
        .order(ended_at: :desc, id: :desc)
        .limit(25)
        .uniq { |entry| [ entry.description, entry.project_id ] }
        .first(5)
    end

    # Contador de pedidos de acesso pendentes pro badge no ícone de admin ("Contas").
    # Só o admin vê a fila (AccessRequest é pré-conta, fora do isolamento por user_id);
    # não-admin sempre 0 (o link de admin nem renderiza pra ele). Cacheado por request.
    def pending_access_requests_count
      return 0 unless Current.user&.admin?

      @pending_access_requests_count ||= AccessRequest.pending.count
    end

    def deny_access
      respond_to do |format|
        format.html { render "shared/forbidden", status: :forbidden }
        format.json { render json: { error: t("errors.forbidden") }, status: :forbidden }
      end
    end
end
