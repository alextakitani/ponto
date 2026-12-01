module Admin
  # Uso do app (Ahoy): pessoas por dia, o que usam, até onde vão, quanto tempo
  # ficam e de onde vêm. Só admin; só contagens e nomes de tela/ação (Q25b).
  # Porte do /platform/usage do NestHQ (01/12/2026). Ver UsageAnalytics.
  class UsageController < BaseController
    PERIODS = { "7" => 7.days, "30" => 30.days, "90" => 90.days }.freeze

    def show
      @period = PERIODS.key?(params[:period]) ? params[:period] : "30"
      @usage = UsageAnalytics.new(PERIODS[@period].ago..Time.current)
      @totals = {
        today: UsageAnalytics.new(Time.current.beginning_of_day..).people.size,
        week: UsageAnalytics.new(7.days.ago..).people.size,
        month: UsageAnalytics.new(30.days.ago..).people.size
      }
      @daily = UsageAnalytics.new(29.days.ago.beginning_of_day..Time.current).daily
    end
  end
end
