# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_28_120000) do
  create_table "access_requests", force: :cascade do |t|
    t.string "email", null: false
    t.string "name"
    t.text "note"
    t.string "status", default: "pending", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_access_requests_on_email"
  end

  create_table "access_tokens", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "token", null: false
    t.string "label"
    t.string "permission", default: "read", null: false
    t.datetime "last_used_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["token"], name: "index_access_tokens_on_token", unique: true
    t.index ["user_id"], name: "index_access_tokens_on_user_id"
  end

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "ahoy_events", force: :cascade do |t|
    t.bigint "visit_id"
    t.bigint "user_id"
    t.string "name", null: false
    t.text "properties"
    t.datetime "time", null: false
    t.index ["name", "time"], name: "index_ahoy_events_on_name_and_time"
    t.index ["user_id"], name: "index_ahoy_events_on_user_id"
    t.index ["visit_id", "name"], name: "index_ahoy_events_on_visit_id_and_name"
    t.index ["visit_id"], name: "index_ahoy_events_on_visit_id"
  end

  create_table "ahoy_visits", force: :cascade do |t|
    t.string "visit_token", null: false
    t.string "visitor_token", null: false
    t.bigint "user_id"
    t.string "ip"
    t.text "user_agent"
    t.text "referrer"
    t.string "referring_domain"
    t.text "landing_page"
    t.string "browser"
    t.string "os"
    t.string "device_type"
    t.string "city"
    t.string "region"
    t.string "country"
    t.decimal "latitude", precision: 10, scale: 8
    t.decimal "longitude", precision: 10, scale: 8
    t.string "utm_source"
    t.string "utm_medium"
    t.string "utm_term"
    t.string "utm_content"
    t.string "utm_campaign"
    t.string "app_version"
    t.datetime "started_at"
    t.index ["user_id"], name: "index_ahoy_visits_on_user_id"
    t.index ["visit_token"], name: "index_ahoy_visits_on_visit_token", unique: true
    t.index ["visitor_token"], name: "index_ahoy_visits_on_visitor_token"
  end

  create_table "clients", force: :cascade do |t|
    t.integer "user_id", null: false
    t.text "name", null: false
    t.integer "rate_cents"
    t.string "currency", default: "BRL", null: false
    t.text "note"
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "name_normalized", null: false
    t.index ["name_normalized"], name: "index_clients_on_name_normalized"
    t.index ["user_id", "name_normalized"], name: "index_clients_on_user_id_and_name_normalized", unique: true
    t.index ["user_id"], name: "index_clients_on_user_id"
  end

  create_table "clockify_imports", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "status", default: "pending", null: false
    t.integer "clients_created", default: 0, null: false
    t.integer "projects_created", default: 0, null: false
    t.integer "tasks_created", default: 0, null: false
    t.integer "tags_created", default: 0, null: false
    t.integer "time_entries_created", default: 0, null: false
    t.text "error_message"
    t.boolean "files_purged", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_clockify_imports_on_user_id"
  end

  create_table "expenses", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "client_id", null: false
    t.integer "recurring_expense_id"
    t.string "description", null: false
    t.date "spent_on", null: false
    t.integer "amount_cents"
    t.string "currency", null: false
    t.integer "source_amount_cents"
    t.string "source_currency"
    t.decimal "exchange_rate", precision: 18, scale: 8
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["client_id"], name: "index_expenses_on_client_id"
    t.index ["recurring_expense_id", "spent_on"], name: "index_expenses_on_recurring_expense_id_and_spent_on", unique: true
    t.index ["recurring_expense_id"], name: "index_expenses_on_recurring_expense_id"
    t.index ["user_id", "spent_on"], name: "index_expenses_on_user_id_and_spent_on"
    t.index ["user_id"], name: "index_expenses_on_user_id"
  end

  create_table "projects", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "client_id"
    t.text "name", null: false
    t.string "color", null: false
    t.integer "rate_cents"
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "name_normalized", null: false
    t.index ["client_id"], name: "index_projects_on_client_id"
    t.index ["name_normalized"], name: "index_projects_on_name_normalized"
    t.index ["user_id", "name_normalized"], name: "index_projects_on_user_id_and_name_normalized", unique: true
    t.index ["user_id"], name: "index_projects_on_user_id"
  end

  create_table "recurring_expenses", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "client_id", null: false
    t.string "description", null: false
    t.integer "amount_cents", null: false
    t.string "currency", null: false
    t.date "generated_through", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["client_id"], name: "index_recurring_expenses_on_client_id"
    t.index ["user_id"], name: "index_recurring_expenses_on_user_id"
  end

  create_table "sessions", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "user_agent"
    t.string "ip_address"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "sign_in_codes", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "code_digest", null: false
    t.datetime "expires_at", null: false
    t.datetime "consumed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expires_at"], name: "index_sign_in_codes_on_expires_at"
    t.index ["user_id"], name: "index_sign_in_codes_on_user_id"
  end

  create_table "taggings", force: :cascade do |t|
    t.integer "tag_id", null: false
    t.integer "time_entry_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["tag_id", "time_entry_id"], name: "index_taggings_on_tag_id_and_time_entry_id", unique: true
    t.index ["tag_id"], name: "index_taggings_on_tag_id"
    t.index ["time_entry_id"], name: "index_taggings_on_time_entry_id"
  end

  create_table "tags", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "name", null: false
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "name_normalized", null: false
    t.index ["name_normalized"], name: "index_tags_on_name_normalized"
    t.index ["user_id", "name_normalized"], name: "index_tags_on_user_id_and_name_normalized", unique: true
    t.index ["user_id"], name: "index_tags_on_user_id"
  end

  create_table "tasks", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "project_id", null: false
    t.text "name", null: false
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "name_normalized", null: false
    t.index ["name_normalized"], name: "index_tasks_on_name_normalized"
    t.index ["project_id", "name_normalized"], name: "index_tasks_on_project_id_and_name_normalized", unique: true
    t.index ["project_id"], name: "index_tasks_on_project_id"
    t.index ["user_id"], name: "index_tasks_on_user_id"
  end

  create_table "time_entries", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "project_id"
    t.integer "task_id"
    t.text "description"
    t.datetime "started_at", null: false
    t.datetime "ended_at"
    t.integer "rate_cents"
    t.string "currency", default: "BRL", null: false
    t.boolean "billable", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "user_id, COALESCE(project_id, 0)", name: "index_time_entries_running_per_user_and_project", unique: true, where: "ended_at IS NULL"
    t.index ["project_id"], name: "index_time_entries_on_project_id"
    t.index ["task_id"], name: "index_time_entries_on_task_id"
    t.index ["user_id", "ended_at"], name: "index_time_entries_finished_on_user_id_and_ended_at", where: "ended_at IS NOT NULL"
    t.index ["user_id", "started_at"], name: "index_time_entries_on_user_id_and_started_at"
    t.index ["user_id"], name: "index_time_entries_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "email", null: false
    t.string "name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "admin", default: false, null: false
    t.datetime "suspended_at"
    t.string "time_zone", default: "America/Sao_Paulo", null: false
    t.string "theme", default: "system", null: false
    t.integer "default_project_id"
    t.string "locale"
    t.datetime "onboarded_at"
    t.string "export_locale"
    t.string "accent", default: "teal", null: false
    t.index ["default_project_id"], name: "index_users_on_default_project_id"
    t.index ["email"], name: "index_users_on_email", unique: true
  end

  add_foreign_key "access_tokens", "users"
  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "clients", "users"
  add_foreign_key "clockify_imports", "users"
  add_foreign_key "expenses", "clients"
  add_foreign_key "expenses", "recurring_expenses", on_delete: :nullify
  add_foreign_key "expenses", "users"
  add_foreign_key "projects", "clients"
  add_foreign_key "projects", "users"
  add_foreign_key "recurring_expenses", "clients"
  add_foreign_key "recurring_expenses", "users"
  add_foreign_key "sessions", "users"
  add_foreign_key "sign_in_codes", "users"
  add_foreign_key "taggings", "tags"
  add_foreign_key "taggings", "time_entries"
  add_foreign_key "tags", "users"
  add_foreign_key "tasks", "projects"
  add_foreign_key "tasks", "users"
  add_foreign_key "time_entries", "projects"
  add_foreign_key "time_entries", "tasks", on_delete: :nullify
  add_foreign_key "time_entries", "users"
  add_foreign_key "users", "projects", column: "default_project_id", on_delete: :nullify
end
