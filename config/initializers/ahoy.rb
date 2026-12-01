# Uso do app: o que as pessoas fazem, pro admin ver o que é usado e o que trava.
# Só server-side — ver `TracksUsage`. Nunca conteúdo de domínio (Q25b).
class Ahoy::Store < Ahoy::DatabaseStore
  # Atrás do Cloudflare Tunnel o app só é alcançável pela Cloudflare, então os
  # headers dela são confiáveis: o IP real (mascarado) e a localização, sem
  # geocoding. País vem sempre; região e cidade só com o Managed Transform "Add
  # visitor location headers" ligado na zona. Sem os headers (dev), fica o do Ahoy.
  def track_visit(data)
    if request
      headers = request.headers
      data[:ip] = Ahoy.mask_ip(headers["CF-Connecting-IP"]) if headers["CF-Connecting-IP"].present?
      data[:country] = headers["CF-IPCountry"].presence unless headers["CF-IPCountry"].in?([ "XX", "T1" ])
      # Header chega em bytes crus: "São Paulo" sem o UTF-8 quebra o INSERT (e o
      # Ahoy engole o erro — a visita some calada).
      data[:region] = headers["CF-Region"]&.dup&.force_encoding(Encoding::UTF_8)&.scrub.presence
      data[:city] = headers["CF-IPCity"]&.dup&.force_encoding(Encoding::UTF_8)&.scrub.presence
    end
    super
  end
end

Ahoy.api = false
Ahoy.geocode = false
Ahoy.mask_ips = true
# Visita só nasce quando um evento é gravado: health check, polling JSON e
# requests que o `TracksUsage` ignora não viram visita.
Ahoy.server_side_visits = :when_needed
Ahoy.visit_duration = 30.minutes
Ahoy.user_method = ->(_controller) { Current.user }
# Erro de rastreio não derruba o request, mas também não some sem rastro no log.
Safely.report_exception_method = ->(e) { Rails.logger.error("[ahoy] #{e.class}: #{e.message}") }
