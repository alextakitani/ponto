# Despesas repassadas (Q81). Herda o piso multi-tenant da ApplicationPolicy (Q23):
# carrega `user_id` direto, então relation_scope/manage? bastam.
class RecurringExpensePolicy < ApplicationPolicy
end
