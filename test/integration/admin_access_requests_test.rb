require "test_helper"

# Fluxo de controle da fila de pedidos no painel (Q35/Q68). A lógica de domínio
# (approve!/reject!) já é testada em access_request_approval_test; aqui checamos o
# WIRING do controller: aprovar cria conta + dispara convite, rejeitar é silencioso,
# e a resposta Turbo Stream remove a linha inline da fila.
class AdminAccessRequestsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    ActionMailer::Base.deliveries.clear
    sign_in_as("chefe@example.com", admin: true)
  end

  test "aprovar cria a conta, dispara o convite e some da fila via Turbo Stream" do
    request = AccessRequest.create!(email: "pede@example.com", name: "Pede")

    assert_difference -> { User.count }, +1 do
      perform_enqueued_jobs do
        post admin_access_request_approval_path(request), as: :turbo_stream
      end
    end

    assert request.reload.approved?
    assert_equal [ "pede@example.com" ], ActionMailer::Base.deliveries.last.to
    # Turbo Stream remove a linha do DOM (id do dom_id do request).
    assert_match "turbo-stream", response.media_type
    assert_match %r{action="remove"[^>]*target="#{ActionView::RecordIdentifier.dom_id(request)}"}, response.body
  end

  test "rejeitar marca rejected, NÃO manda e-mail e some da fila via Turbo Stream" do
    request = AccessRequest.create!(email: "nao@example.com")

    assert_no_emails do
      perform_enqueued_jobs do
        post admin_access_request_rejection_path(request), as: :turbo_stream
      end
    end

    assert request.reload.rejected?
    assert_match %r{action="remove"[^>]*target="#{ActionView::RecordIdentifier.dom_id(request)}"}, response.body
  end

  test "aprovar sem Turbo (HTML) redireciona pro painel" do
    request = AccessRequest.create!(email: "html@example.com")

    perform_enqueued_jobs { post admin_access_request_approval_path(request) }
    assert_redirected_to admin_root_path
  end

  # Regressão: aprovar/reprovar removia a linha da fila mas deixava o badge do menu
  # com o número velho até um full page load (Fizzy #21).
  test "aprovar atualiza o badge de pendências no menu" do
    request = AccessRequest.create!(email: "pede@example.com")
    AccessRequest.create!(email: "outro@example.com")

    perform_enqueued_jobs { post admin_access_request_approval_path(request), as: :turbo_stream }

    assert_match %r{action="replace"[^>]*target="pending-access-requests-badge"}, response.body
    # Sobrou 1 pendente: o badge continua, agora com o número novo.
    assert_select "turbo-stream[target=pending-access-requests-badge] template" do
      assert_select "span.shell-nav__badge", text: "1"
    end
  end

  test "reprovar o último pendente esvazia o badge em vez de deixar o número velho" do
    request = AccessRequest.create!(email: "nao@example.com")

    perform_enqueued_jobs { post admin_access_request_rejection_path(request), as: :turbo_stream }

    # Fila zerada: o wrapper volta SEM o span (e precisa continuar existindo, senão
    # o próximo stream não teria alvo).
    assert_select "turbo-stream[target=pending-access-requests-badge] template" do
      assert_select "span#pending-access-requests-badge", count: 1
      assert_select "span.shell-nav__badge", count: 0
    end
  end
end
