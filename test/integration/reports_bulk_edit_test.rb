require "test_helper"

# Edição em massa na tabela Detailed: testamos o fluxo do controller (recarrega o
# relatório no mesmo recorte, toast de sucesso/erro). As regras do lote vivem em
# TimeEntry::BatchTest.
class ReportsBulkEditTest < ActionDispatch::IntegrationTest
  setup do
    @user = sign_in_as("report-bulk@example.com")
    @entries = [ 12, 14 ].map do |hour|
      @user.time_entries.create!(started_at: Time.utc(2026, 7, 10, hour), ended_at: Time.utc(2026, 7, 10, hour + 1))
    end
  end

  test "PATCH aplica às selecionadas e recarrega o relatório inteiro no mesmo recorte" do
    patch time_entry_batch_path,
      params: { ids: @entries.map(&:id), batch: { billable: "false" }, period: "month", from: "2026-07-01" },
      headers: turbo_headers

    assert_response :success
    assert_turbo_stream action: :replace, target: "report_body"
    assert_turbo_stream action: :replace, target: "flash"
    assert_select "[data-total='duration']", text: /02:00:00/
    assert @entries.map(&:reload).none?(&:billable?)
  end

  test "erro de validação não grava nada e responde 422 com o toast" do
    project = @user.projects.create!(name: "Proj")
    task = @user.tasks.create!(name: "Task", project: project)

    patch time_entry_batch_path,
      params: { ids: @entries.map(&:id), batch: { billable: "false", task_id: task.id }, period: "month" },
      headers: turbo_headers

    assert_response :unprocessable_entity
    assert_turbo_stream status: :unprocessable_entity, action: :replace, target: "flash"
    assert @entries.map(&:reload).all?(&:billable?)
  end

  private
    def turbo_headers
      { "Accept" => "text/vnd.turbo-stream.html, text/html" }
    end
end
