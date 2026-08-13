require "test_helper"

# Lógica NOSSA do captcha (card #18). A chamada HTTP à Cloudflare não é nossa —
# o que testamos é o predicado de configuração e o que decidimos a partir de cada
# resposta possível do siteverify (approves?), sem tocar a rede e sem mocking
# (a suíte não usa stub — ver CLAUDE.md).
class TurnstileTest < ActiveSupport::TestCase
  # ── configured?: o app só protege com AS DUAS chaves ────────────────────────
  # Meia configuração renderiza widget que ninguém valida — pior que nada.

  test "configuração exige as duas chaves" do
    assert_not configured?(nil, nil)
    assert_not configured?("0xSITE", nil)
    assert_not configured?(nil, "0xSECRET")
    assert configured?("0xSITE", "0xSECRET")
  end

  # Credentials com a linha presente mas vazia é o mesmo que ausente.
  test "chave em branco conta como ausente" do
    assert_not configured?("", "0xSECRET")
    assert_not configured?("0xSITE", "  ")
  end

  # ── approves?: o que fazemos com cada resposta do siteverify ────────────────

  test "success true com a action esperada aprova" do
    assert Turnstile.approves?({ "success" => true, "action" => Turnstile::ACCESS_REQUEST_ACTION })
  end

  test "success false reprova" do
    assert_not Turnstile.approves?({ "success" => false, "error-codes" => [ "invalid-input-response" ] })
  end

  # Token colhido em outra superfície da mesma conta não vale aqui.
  test "action divergente reprova mesmo com success true" do
    assert_not Turnstile.approves?({ "success" => true, "action" => "outra_coisa" })
  end

  # Fail-open deliberado: Cloudflare indisponível (nil) não derruba o pedido de
  # acesso — o captcha freia abuso, não autentica, e o AccessRequest ainda passa
  # pela aprovação manual do admin (Q24).
  test "resposta indisponível deixa passar" do
    assert Turnstile.approves?(nil)
  end

  # ── verify: os curtos-circuitos que não dependem de rede ────────────────────

  # Self-hosted sem conta na Cloudflare: o captcha não pode barrar ninguém.
  # Em test não há credentials de turnstile, então configured? é false de fato.
  test "sem configuração deixa passar sem verificar" do
    assert_not Turnstile.configured?, "test não deve ter chaves de turnstile configuradas"

    assert Turnstile.verify(nil)
    assert Turnstile.verify("qualquer-coisa")
  end

  private
    # configured? lê as credentials; keys_present? é a MESMA regra isolada do
    # arquivo cifrado — é ela que os testes acima exercitam.
    def configured?(site, secret) = Turnstile.keys_present?(site, secret)
end
