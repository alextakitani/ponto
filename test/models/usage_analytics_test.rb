require "test_helper"

# Agregação do painel de uso (porte do NestHQ): pessoa = user ou navegador, funil
# sobre quem entrou logado, tempo por visita, falhas com nomes de campo.
class UsageAnalyticsTest < ActiveSupport::TestCase
  setup do
    @user = create_user(email: "dono@example.com")
    @visit = Ahoy::Visit.create!(visit_token: "v1", visitor_token: "p1", user: @user, device_type: "Desktop", country: "PT", started_at: 1.hour.ago)
    [ [ "$view", { page: "home#show" }, 50.minutes.ago ],
      [ "timers#create", { ok: true }, 45.minutes.ago ],
      [ "clients#create", { ok: false, status: 422, errors: [ "name" ] }, 40.minutes.ago ] ].each do |name, properties, time|
      Ahoy::Event.create!(visit: @visit, user: @user, name: name, properties: properties, time: time)
    end
    anonymous = Ahoy::Visit.create!(visit_token: "v2", visitor_token: "p2", started_at: 1.hour.ago)
    Ahoy::Event.create!(visit: anonymous, name: "$view", properties: { page: "landing#show" }, time: 30.minutes.ago)
  end

  def usage = UsageAnalytics.new(1.day.ago..Time.current)

  test "conta pessoas logadas e anônimas uma vez cada" do
    assert_equal 2, usage.people.size
  end

  test "funil só entre os logados" do
    funnel = usage.funnel.to_h { [ _1[:key], _1[:people] ] }

    assert_equal 1, funnel["opened"]
    assert_equal 1, funnel["timer"]
    assert_equal 0, funnel["report"]
  end

  test "falhas trazem status e nomes de campo" do
    failure = usage.failures.sole

    assert_equal "clients#create", failure[:name]
    assert_equal({ 422 => 1 }, failure[:statuses])
    assert_equal({ "name" => 1 }, failure[:fields])
  end

  test "tempo de uso vai do primeiro ao último evento da visita" do
    assert_equal 600, usage.time_per_person[:total_seconds]
  end

  test "landing conta visitante anônimo" do
    assert_equal 1, usage.landing[:visitors]
  end

  test "aparelho e país por pessoa" do
    assert_equal [ { name: "Desktop", people: 1 } ], usage.devices
    assert_equal [ { name: "PT", people: 1 } ], usage.countries
  end
end
