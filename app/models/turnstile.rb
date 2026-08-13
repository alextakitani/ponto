# Captcha do formulário público "pedir acesso" (card #18): Cloudflare Turnstile.
#
# OPCIONAL por design — o Ponto é self-hosted e quem clona não tem,
# necessariamente, conta na Cloudflare. Sem as chaves nas credentials o widget
# não renderiza e a verificação passa direto, exatamente como o app se comportava
# antes de existir captcha. Mesmo espírito do bootstrap (Q37/Q38): o app degrada
# em vez de quebrar quando o operador não configurou algo.
#
# As chaves moram nas credentials (padrão do smtp.password, decisão 13/08) —
# `bin/rails credentials:edit`:
#
#   turnstile:
#     site_key: 0x...    # PÚBLICA: vai no HTML (data-sitekey)
#     secret_key: 0x...  # SEGREDO: só server-side, no siteverify
#
# Em test/dev valem as chaves de teste da Cloudflare, que sempre passam sem rede:
#   site 1x00000000000000000000AA / secret 1x0000000000000000000000000000000AA
module Turnstile
  VERIFY_URL = "https://challenges.cloudflare.com/turnstile/v0/siteverify".freeze

  # Rótulo da superfície protegida (o siteverify devolve de volta; conferimos pra
  # que um token colhido em outro form da mesma conta não sirva aqui).
  ACCESS_REQUEST_ACTION = "access_request".freeze

  # Timeout curto: a landing é pública e o siteverify está no caminho do POST.
  # Cloudflare fora do ar não pode pendurar o request do usuário.
  TIMEOUT = 5

  class << self
    def site_key   = credentials[:site_key].presence
    def secret_key = credentials[:secret_key].presence

    # Só protege quando o operador configurou AS DUAS chaves. Meia configuração
    # (site sem secret) renderizaria um widget que ninguém valida — pior que nada.
    #
    # SEMPRE desligado em test: captcha em suíte automatizada não protege nada e
    # colocaria uma chamada de rede no caminho de todo teste do pedido de acesso.
    # A lógica de decisão continua coberta (approves?/keys_present?).
    def configured?
      return false if Rails.env.test?

      keys_present?(site_key, secret_key)
    end

    # A regra em si, isolada das credentials pra ser testável sem o arquivo cifrado.
    def keys_present?(site, secret) = site.present? && secret.present?

    # Interpreta a resposta do siteverify. Separado do transporte pra ser testável
    # sem rede (a suíte não usa mocking — ver CLAUDE.md).
    def approves?(payload, action: ACCESS_REQUEST_ACTION)
      return true if payload.nil? # indisponível → não bloqueia (fail-open, ver verify)

      payload["success"] == true && payload["action"] == action
    end

    # true = pode seguir. Sem configuração, não há o que verificar → true.
    # Falha de rede/timeout também devolve true: a Cloudflare indisponível não
    # pode derrubar o pedido de acesso (o captcha freia abuso, não é autenticação
    # — e o AccessRequest ainda passa pela aprovação manual do admin, Q24).
    def verify(token, remote_ip: nil, action: ACCESS_REQUEST_ACTION)
      return true unless configured?
      return false if token.blank?

      approves?(post_siteverify(token, remote_ip), action: action)
    rescue StandardError => e
      # Idem: erro nosso não vira porta fechada pro usuário legítimo.
      Rails.logger.warn("[turnstile] verificação falhou: #{e.class}: #{e.message}")
      true
    end

    private
      def credentials = Rails.application.credentials.turnstile || {}

      # nil = não deu pra falar com a Cloudflare (o chamador trata como "não bloqueia").
      # Net::HTTP.post_form não aceita timeout, então montamos o request na mão —
      # sem isso a landing pendura o POST até o timeout default (60s).
      def post_siteverify(token, remote_ip)
        body = { secret: secret_key, response: token }
        body[:remoteip] = remote_ip if remote_ip.present?

        uri = URI(VERIFY_URL)
        request = Net::HTTP::Post.new(uri)
        request.set_form_data(body)

        response = Net::HTTP.start(uri.host, uri.port,
              use_ssl: true, open_timeout: TIMEOUT, read_timeout: TIMEOUT) do |http|
          http.request(request)
        end

        response.is_a?(Net::HTTPSuccess) ? JSON.parse(response.body) : nil
      end
  end
end
