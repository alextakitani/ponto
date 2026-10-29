# Índices compostos pras queries que o app de fato emite sobre time_entries — TODAS
# filtram por user_id (Q23) e depois ordenam/recortam por um timestamp:
#   (user_id, started_at): ordem do tracker (started_at DESC), range do relatório
#     (Report#base_relation), dia contínuo do "Carregar mais", since/until do JSON.
#   (user_id, ended_at) só das FINALIZADAS: "Recentes" da palette (ended_at DESC,
#     roda em TODA página) e a checagem de sobreposição (`? < ended_at`) em cada
#     save. Parcial de propósito: o timer rodando (`ended_at IS NULL`) continua
#     servido pelo índice parcial único já existente (com o índice cheio o planner
#     preferia este, à toa — o parcial já é a resposta exata pra essa busca).
# Com só o índice em user_id o SQLite varria as entries inteiras do user e ordenava
# num TEMP B-TREE a cada request — cresce linear com o histórico.
class AddCompositeIndexesToTimeEntries < ActiveRecord::Migration[8.1]
  def change
    add_index :time_entries, [ :user_id, :started_at ]
    add_index :time_entries, [ :user_id, :ended_at ], where: "ended_at IS NOT NULL",
      name: "index_time_entries_finished_on_user_id_and_ended_at"
  end
end
