# Uso do app num período, a partir do Ahoy (ver TracksUsage) — porte do
# UsageAnalytics do NestHQ (01/12/2026). Pessoa = o usuário logado ou, sem login,
# o navegador (visitor_token). Só contagens e nomes de tela/ação — nunca dado de
# domínio (Q25b: o admin segue cego pro conteúdo alheio).
#
# Agrega em Ruby a partir de um pluck só: o volume é de app pequeno.
class UsageAnalytics
  # A visita que começou antes do login ganha o user_id depois: os eventos dela de
  # antes do login contam pra mesma pessoa.
  PERSON = "COALESCE('u' || ahoy_events.user_id, 'u' || ahoy_visits.user_id, 'v' || ahoy_visits.visitor_token)"

  # Quem usou cada coisa, entre as pessoas que abriram o app logadas no período.
  # "view:" = abriu a tela; sem prefixo = fez a ação.
  FUNNEL = {
    "opened" => [],
    "timer" => %w[timers#create],
    "manual_entry" => %w[time_entries#create],
    "report" => %w[view:reports#index],
    "export" => %w[reports#export],
    "client" => %w[clients#create],
    "project" => %w[projects#create],
    "tag" => %w[tags#create],
    "recurring_expense" => %w[clients/recurring_expenses#create],
    "token" => %w[access_tokens#create]
  }.freeze

  DURATION_BUCKETS = { "lt_1m" => 0...60, "1_5m" => 60...300, "5_15m" => 300...900, "15_60m" => 900...3600, "gt_1h" => 3600.. }.freeze

  Event = Data.define(:name, :time, :properties, :visit_id, :person) do
    def key = name == "$view" ? "view:#{properties["page"]}" : name
    def logged_in? = person.start_with?("u")
  end

  def initialize(period)
    @period = period
  end

  def people
    @people ||= events.map(&:person).uniq
  end

  # Pessoas por dia, separando quem apareceu pela primeira vez naquele dia.
  def daily
    first_seen = Ahoy::Event.joins(:visit).group(Arel.sql(PERSON)).minimum(:time).transform_values(&:to_date)
    by_day = events.group_by { |event| event.time.to_date }
    days.map do |day|
      persons = Array(by_day[day]).map(&:person).uniq
      fresh = persons.count { |person| first_seen[person] == day }
      { date: day, new: fresh, returning: persons.size - fresh }
    end
  end

  def funnel
    logged = events.select(&:logged_in?)
    total = logged.map(&:person).uniq.size
    FUNNEL.map do |key, names|
      count = logged.select { |event| names.empty? || names.include?(event.key) }.map(&:person).uniq.size
      { key: key, people: count, percent: total.zero? ? 0 : (count * 100.0 / total).round }
    end
  end

  # Toda ação (não-tela), da mais usada: vezes, pessoas e quantas voltaram com erro.
  def features
    events.reject { |event| event.name == "$view" }.group_by(&:name).map do |name, rows|
      { name: name, count: rows.size, people: rows.map(&:person).uniq.size,
        failed: rows.count { |event| event.properties["ok"] == false } }
    end.sort_by { |row| -row[:count] }
  end

  def pages
    views.group_by { |event| event.properties["page"] }.map do |page, rows|
      { page: page, views: rows.size, people: rows.map(&:person).uniq.size }
    end.sort_by { |row| -row[:views] }.first(30)
  end

  # Ações que voltaram com erro: por status HTTP e pelos campos que falharam.
  def failures
    events.select { |event| event.properties["ok"] == false }.group_by(&:name).map do |name, rows|
      { name: name, count: rows.size, people: rows.map(&:person).uniq.size,
        statuses: rows.filter_map { |event| event.properties["status"] }.tally,
        fields: rows.flat_map { |event| Array(event.properties["errors"]) }.tally.sort_by { |_, n| -n }.to_h }
    end.sort_by { |row| -row[:count] }
  end

  # Tempo de uso: do primeiro ao último evento de cada visita, somado por pessoa.
  def time_per_person
    seconds = events.group_by(&:visit_id).values
      .map { |rows| [ rows.first.person, rows.map(&:time).max - rows.map(&:time).min ] }
      .group_by(&:first).transform_values { |pairs| pairs.sum(&:last) }.values.sort
    {
      buckets: DURATION_BUCKETS.map { |key, range| { key: key, people: seconds.count { |s| range.cover?(s) } } },
      total_seconds: seconds.sum.round, avg_seconds: seconds.empty? ? 0 : (seconds.sum / seconds.size).round,
      median_seconds: seconds.empty? ? 0 : seconds[seconds.size / 2].round
    }
  end

  # Quantas pessoas usaram em 2 dias diferentes ou mais, e em 7 ou mais.
  def returned
    active_days = events.group_by(&:person).transform_values { |rows| rows.map { |event| event.time.to_date }.uniq.size }
    { two_days: active_days.count { |_, n| n >= 2 }, seven_days: active_days.count { |_, n| n >= 7 }, people: active_days.size }
  end

  def devices = by_person(:device_type)
  def countries = by_person(:country)
  def regions = by_person(:region)

  # De onde vieram — sem contar o próprio site (link interno).
  def referrers
    by_person(:referring_domain) { |visit| visit[:referring_domain] if visit[:referring_domain] != visit[:host] }
  end

  # Da landing ao pedido de acesso e à conta criada.
  def landing
    {
      visitors: views.reject(&:logged_in?).select { |event| event.properties["page"] == "landing#show" }.map(&:person).uniq.size,
      access_requests: events.count { |event| event.name == "access_requests#create" && event.properties["ok"] },
      accounts: User.where(created_at: @period).count
    }
  end

  private
    def events
      @events ||= Ahoy::Event.joins(:visit).where(time: @period).order(:time)
        .pluck(:name, :time, :properties, :visit_id, Arel.sql(PERSON))
        .map { |name, time, properties, visit_id, person| Event.new(name, time, parse(properties), visit_id, person) }
    end

    def views
      events.select { |event| event.name == "$view" }
    end

    def parse(value)
      value.is_a?(String) ? (JSON.parse(value) rescue {}) : value.to_h
    end

    def days
      from = (@period.begin || events.first&.time || Time.current).to_date
      (from..(@period.end || Time.current).to_date).to_a
    end

    # Visitas com evento no período, contando cada pessoa uma vez por valor.
    def by_person(column)
      visits = Ahoy::Visit.where(id: events.map(&:visit_id).uniq)
        .pluck(column, :landing_page, :user_id, :visitor_token).map do |value, landing_page, user_id, token|
          { column => value, host: (URI(landing_page.to_s).host rescue nil), person: user_id ? "u#{user_id}" : "v#{token}" }
        end
      visits.filter_map { |visit| [ block_given? ? yield(visit) : visit[column], visit[:person] ] }
        .reject { |value, _| value.blank? }.uniq.group_by(&:first)
        .map { |value, rows| { name: value, people: rows.size } }.sort_by { |row| -row[:people] }.first(15)
    end
end
