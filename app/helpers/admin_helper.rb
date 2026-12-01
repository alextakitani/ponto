module AdminHelper
  # Duração curta do painel de uso: "45s", "12min", "3h05".
  def usage_duration(seconds)
    seconds = seconds.to_i
    if seconds < 60 then "#{seconds}s"
    elsif seconds < 3600 then "#{seconds / 60}min"
    else format("%dh%02d", seconds / 3600, (seconds % 3600) / 60)
    end
  end

  # Rótulo em PT do status derivado da conta (Q31).
  def user_status_label(user)
    t("admin.users.statuses.#{user.status}")
  end
end
