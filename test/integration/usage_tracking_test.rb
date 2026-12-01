require "test_helper"

# O que o TracksUsage grava (e o que não), e quem vê o painel.
class UsageTrackingTest < ActionDispatch::IntegrationTest
  # Sem User-Agent de navegador o Ahoy trata o request como bot e não grava.
  BROWSER = { "User-Agent" => "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36" }.freeze

  test "tela aberta vira $view com o controller#action, sem query string" do
    user = sign_in_as("dono@example.com")
    Ahoy::Event.delete_all

    get reports_path(description: "segredo do cliente"), headers: BROWSER

    event = Ahoy::Event.where(name: "$view").sole
    assert_equal({ "page" => "reports#index" }, event.properties)
    assert_equal user, event.user
  end

  test "ação com erro de validação grava ok=false e só o nome do campo" do
    sign_in_as("dono@example.com")
    Ahoy::Event.delete_all

    post clients_path, params: { client: { name: "", currency: "BRL" } }, headers: BROWSER

    event = Ahoy::Event.find_by!(name: "clients#create")
    assert_equal false, event.properties["ok"]
    assert_includes event.properties["errors"], "name"
    assert_not_includes event.properties.to_json, "BRL"
  end

  test "export do relatório conta como ação" do
    sign_in_as("dono@example.com")
    Ahoy::Event.delete_all

    get export_reports_path(format: :csv), headers: BROWSER

    assert Ahoy::Event.exists?(name: "reports#export")
  end

  test "chamada por token (CLI/extensão) não é medida" do
    user = User.create!(email: "ext@example.com")
    token = user.access_tokens.create!(permission: "write")

    post clients_path, params: { client: { name: "Acme", currency: "BRL" } }, headers: BROWSER.merge("Authorization" => "Bearer #{token.token}"), as: :json

    assert_response :created
    assert_not Ahoy::Event.exists?(name: "clients#create")
  end

  test "o painel é só do admin, e o admin não é medido" do
    sign_in_as("dono@example.com")
    get admin_usage_path
    assert_response :forbidden

    sign_in_as("admin@example.com", admin: true)
    Ahoy::Event.delete_all
    visit = Ahoy::Visit.create!(visit_token: "v1", visitor_token: "p1", device_type: "Desktop", country: "PT", started_at: 1.hour.ago)
    Ahoy::Event.create!(visit: visit, name: "clients#create", properties: { ok: false, status: 422, errors: [ "name" ] }, time: 10.minutes.ago)
    Ahoy::Event.create!(visit: visit, name: "$view", properties: { page: "landing#show" }, time: 20.minutes.ago)
    get admin_usage_path(period: "7"), headers: BROWSER
    assert_response :success
    assert_equal 0, Ahoy::Event.where("properties LIKE ?", "%admin/usage%").count
  end
end
