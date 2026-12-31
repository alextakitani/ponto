require "test_helper"

class Report::ClientFacetsTest < ActiveSupport::TestCase
  setup do
    @user = create_user
    @acme = @user.clients.create!(name: "Acme")
    @exato = @user.clients.create!(name: "Exato")
    @idle = @user.clients.create!(name: "Parado")
    @acme_project = @user.projects.create!(name: "A", client: @acme)
    entry(hours: 3, project: @acme_project)
    entry(day: 11, hours: 1, project: @user.projects.create!(name: "E", client: @exato))
  end

  test "ignora o filtro de cliente e marca os selecionados" do
    facets = facets_for(client_ids: [ @acme.id ])

    assert_equal [ [ "Acme", 3, 75.0, true ], [ "Exato", 1, 25.0, false ] ], summarize(facets)
    assert_equal 4.hours, facets.total_seconds
  end

  test "respeita os demais filtros" do
    assert_equal [ "Acme" ], facets_for(project_ids: [ @acme_project.id ]).to_a.map(&:label)
  end

  test "cliente marcado sem tempo no período continua listado" do
    assert_equal [ "Parado", 0, 0.0, true ], summarize(facets_for(client_ids: [ @idle.id ])).last
  end

  test "sem cliente é um balde próprio, no fim" do
    entry(day: 12, hours: 4)

    assert_equal Report::Filters::NONE, facets_for.to_a.last.id
    assert_equal 50.0, facets_for.to_a.last.share
  end

  test "id de cliente de outro user não aparece" do
    foreign = create_user(email: "outro@example.com").clients.create!(name: "Alheio")

    assert_not_includes facets_for(client_ids: [ foreign.id ]).to_a.map(&:label), "Alheio"
  end

  private
    def entry(hours:, day: 10, project: nil)
      started = Time.utc(2026, 7, day, 12, 0)
      @user.time_entries.create!(started_at: started, ended_at: started + hours.hours, project: project)
    end

    def facets_for(**filters)
      period = Report::Period.new(preset: "month", today: Date.new(2026, 7, 15), time_zone: @user.time_zone)
      Report.new(user: @user, period: period, filters: Report::Filters.new(**filters)).client_facets
    end

    def summarize(facets)
      facets.to_a.map { |facet| [ facet.label, facet.duration_seconds / 3600, facet.share, facet.selected ] }
    end
end
