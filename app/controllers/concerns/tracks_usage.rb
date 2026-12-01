# Uso do app (Ahoy), registrado no servidor, sem JS (porte do NestHQ, 01/12/2026):
# - toda tela aberta (GET HTML) vira `$view` com `page` = "controller#action";
# - todo download (export do relatório/dos dados) vira um evento "controller#action";
# - toda ação (POST/PATCH/DELETE) vira um evento "controller#action" com `ok`
#   (false quando voltou com erro ou status >= 400), o `status` HTTP e, em erro
#   de validação, os NOMES dos campos que falharam — nunca os valores.
# Nunca grava conteúdo de domínio (Q25b): nem query string, nem params.
#
# Fora da medição: o admin (`Admin::`, Mission Control) e as chamadas por token
# (CLI/extensão) — sem cookie, cada uma viraria uma visita solta.
module TracksUsage
  extend ActiveSupport::Concern

  included do
    after_action :track_usage, unless: :skip_usage_tracking?
  end

  private
    def track_usage
      page = "#{controller_path}##{action_name}"
      if request.get? && download?
        ahoy.track page, ok: true, status: response.status
      elsif request.get?
        return unless request.format.html? && response.successful?

        ahoy.track "$view", page: page
      else
        ahoy.track page, { ok: response.status < 400, status: response.status, errors: usage_error_fields }.compact
      end
      # A visita que começou antes do login passa a ser da pessoa.
      ahoy.authenticate(Current.user) if Current.user
    end

    def skip_usage_tracking?
      controller_path.start_with?("admin/", "mission_control/") || request.authorization.to_s.start_with?("Bearer")
    end

    # Export do relatório e dos dados: GET que baixa arquivo conta como ação.
    def download?
      response.successful? && response.headers["Content-Disposition"].to_s.start_with?("attachment")
    end

    # Campos que falharam na validação do record principal do controller (o ivar
    # com o nome do recurso: @client, @expense…). Só os nomes.
    def usage_error_fields
      record = instance_variable_get("@#{controller_name.singularize}")
      record.errors.attribute_names.presence if record.respond_to?(:errors) && record.errors.any?
    end
end
