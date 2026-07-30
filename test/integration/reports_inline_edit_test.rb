require "test_helper"

# Fatia 5.3 — edição inline na tabela Detailed do relatório: editar/excluir/dividir
# uma entry DIRETO na tela de Relatórios, sem sair pra /home. As mesmas ações do
# TimeEntriesController/TimeEntries::SplitsController servem os dois contextos
# (tracker e report); o marcador `report_context=1` (+ o recorte da URL) decide qual
# stream volta. Testamos o FLUXO DE CONTROLE nosso — que o contexto certo devolve o
# stream certo (report_body vs tracker_entries) e que os totais recarregam — não a
# lógica de domínio do TimeEntry (coberta em outros testes) nem texto de tela.
class ReportsInlineEditTest < ActionDispatch::IntegrationTest
  setup do
    @user = sign_in_as("report-inline@example.com")
    @user.update!(time_zone: "America/Sao_Paulo")
  end

  def turbo_headers
    { "Accept" => "text/vnd.turbo-stream.html, text/html" }
  end

  test "GET edit com report_context troca a linha pelo form (não usa o Frame do tracker)" do
    project = @user.projects.create!(name: "Proj")
    entry = @user.time_entries.create!(
      project: project,
      description: "Teste",
      started_at: Time.utc(2026, 7, 10, 12, 0, 0),
      ended_at: Time.utc(2026, 7, 10, 13, 0, 0)
    )

    get edit_time_entry_path(entry, report_context: 1, period: "month", from: "2026-07-01"),
      headers: turbo_headers

    assert_response :success
    assert_equal Mime[:turbo_stream], response.media_type
    assert_turbo_stream action: :replace, target: "report_time_entry_#{entry.id}"
    assert_select "form[action='#{time_entry_path(entry)}']"
    # O recorte do relatório (período) reemitido como hidden field — sem isto,
    # salvar reconstruiria o relatório no período DEFAULT em vez do atual.
    assert_select "input[type=hidden][name='period'][value='month']"
  end

  test "PATCH com report_context salva e recarrega o relatório inteiro (não o tracker)" do
    project = @user.projects.create!(name: "Proj")
    entry = @user.time_entries.create!(
      project: project,
      description: "Antes",
      started_at: Time.utc(2026, 7, 10, 12, 0, 0),
      ended_at: Time.utc(2026, 7, 10, 13, 0, 0)
    )

    patch time_entry_path(entry),
      params: {
        time_entry: { description: "Depois" },
        report_context: 1, period: "month", from: "2026-07-01"
      },
      headers: turbo_headers

    assert_response :success
    assert_equal Mime[:turbo_stream], response.media_type
    # Alvo é o CORPO INTEIRO do relatório (métricas+tabela), não a linha nem o
    # tracker — os totais do topo têm que bater com a tabela.
    assert_turbo_stream action: :replace, target: "report_body"
    assert_no_match(/target="tracker_entries"/, response.body)
    assert_select "[data-total='duration']", text: /01:00:00/
    assert_equal "Depois", entry.reload.description
  end

  test "PATCH inválido com report_context re-renderiza a LINHA com os erros" do
    entry = @user.time_entries.create!(
      description: "Antes",
      started_at: Time.utc(2026, 7, 10, 12, 0, 0),
      ended_at: Time.utc(2026, 7, 10, 13, 0, 0)
    )

    patch time_entry_path(entry),
      params: {
        time_entry: { started_at: "2026-07-10T14:00", ended_at: "2026-07-10T13:00" },
        report_context: 1, period: "month"
      },
      headers: turbo_headers

    assert_turbo_stream status: :unprocessable_entity, action: :replace, target: "report_time_entry_#{entry.id}"
    assert_select ".form-errors"
    # Nada foi persistido.
    assert_equal Time.utc(2026, 7, 10, 13, 0, 0), entry.reload.ended_at
  end

  test "DELETE com report_context remove a entry e recarrega o relatório inteiro" do
    entry = @user.time_entries.create!(
      description: "Some",
      started_at: Time.utc(2026, 7, 10, 12, 0, 0),
      ended_at: Time.utc(2026, 7, 10, 13, 0, 0)
    )

    assert_difference -> { @user.time_entries.count }, -1 do
      delete time_entry_path(entry),
        params: { report_context: 1, period: "month" },
        headers: turbo_headers
    end

    assert_response :success
    assert_turbo_stream action: :replace, target: "report_body"
    assert_no_match(/target="tracker_entries"/, response.body)
  end

  test "GET show (Cancelar) com report_context repõe o corpo do relatório sem mudar dados" do
    entry = @user.time_entries.create!(
      description: "Intacta",
      started_at: Time.utc(2026, 7, 10, 12, 0, 0),
      ended_at: Time.utc(2026, 7, 10, 13, 0, 0)
    )

    get time_entry_path(entry, report_context: 1, period: "month"), headers: turbo_headers

    assert_response :success
    assert_turbo_stream action: :replace, target: "report_body"
    assert_equal "Intacta", entry.reload.description
  end

  test "split com report_context quebra a entry e recarrega o relatório inteiro" do
    entry = @user.time_entries.create!(
      description: "Bloco",
      started_at: Time.utc(2026, 7, 10, 12, 0, 0),
      ended_at: Time.utc(2026, 7, 10, 14, 0, 0)
    )

    assert_difference -> { @user.time_entries.count }, +1 do
      post time_entry_split_path(entry),
        params: { split: { cut: "2026-07-10T10:00" }, report_context: 1, period: "month" },
        headers: turbo_headers
    end

    assert_response :success
    assert_turbo_stream action: :replace, target: "report_body"
    assert_no_match(/target="tracker_entries"/, response.body)
  end

  test "split inválido com report_context devolve 422 e recarrega o corpo (sem criar nada)" do
    entry = @user.time_entries.create!(
      description: "Bloco",
      started_at: Time.utc(2026, 7, 10, 12, 0, 0),
      ended_at: Time.utc(2026, 7, 10, 14, 0, 0)
    )

    assert_no_difference -> { @user.time_entries.count } do
      post time_entry_split_path(entry),
        params: { split: { cut: "2026-07-10T20:00" }, report_context: 1, period: "month" },
        headers: turbo_headers
    end

    assert_turbo_stream status: :unprocessable_entity, action: :replace, target: "report_body"
  end

  test "isolamento: editar/excluir entry de outro user a partir do report dá 404" do
    other = create_user(email: "outro-report@example.com")
    alheio = other.time_entries.create!(
      description: "Privado",
      started_at: Time.utc(2026, 7, 10, 12, 0, 0),
      ended_at: Time.utc(2026, 7, 10, 13, 0, 0)
    )

    get edit_time_entry_path(alheio, report_context: 1), headers: turbo_headers
    assert_response :not_found

    delete time_entry_path(alheio), params: { report_context: 1 }, headers: turbo_headers
    assert_response :not_found
  end

  test "fluxo do TRACKER continua intacto (sem report_context, mesmo mandando Accept turbo-stream)" do
    entry = @user.time_entries.create!(
      description: "Tracker",
      started_at: Time.utc(2026, 7, 10, 12, 0, 0),
      ended_at: Time.utc(2026, 7, 10, 13, 0, 0)
    )

    # Editar via Turbo FRAME (padrão do tracker) — mesmo com Accept turbo-stream,
    # sem report_context o Rails não cai no branch do report.
    get edit_time_entry_path(entry), headers: turbo_headers.merge("Turbo-Frame" => ActionView::RecordIdentifier.dom_id(entry))
    assert_response :success
    assert_select "turbo-frame##{ActionView::RecordIdentifier.dom_id(entry)} form"

    patch time_entry_path(entry),
      params: { time_entry: { description: "Tracker editado" } },
      headers: turbo_headers.merge("Turbo-Frame" => ActionView::RecordIdentifier.dom_id(entry))

    assert_response :success
    assert_turbo_stream action: :replace, target: "tracker_entries"
    assert_equal "Tracker editado", entry.reload.description

    assert_difference -> { @user.time_entries.count }, -1 do
      delete time_entry_path(entry), headers: turbo_headers
    end
    assert_response :success
    assert_turbo_stream action: :replace, target: "tracker_entries"
  end
end
