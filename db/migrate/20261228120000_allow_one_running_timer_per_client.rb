# Timer único passa de "um por user" pra "um por CLIENTE" (Q82): dá pra cronometrar
# dois clientes ao mesmo tempo. O cliente mora no Project, então o índice não o
# alcança — a regra por cliente é validada no TimeEntry; aqui fica a rede de segurança
# contra a race do submit duplicado (mesmo projeto, ou os dois sem projeto).
class AllowOneRunningTimerPerClient < ActiveRecord::Migration[8.1]
  def change
    remove_index :time_entries, :user_id, unique: true, where: "ended_at IS NULL",
      name: "index_time_entries_running_per_user"
    add_index :time_entries, "user_id, COALESCE(project_id, 0)", unique: true, where: "ended_at IS NULL",
      name: "index_time_entries_running_per_user_and_project"
  end
end
