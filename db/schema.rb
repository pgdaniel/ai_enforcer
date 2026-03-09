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

ActiveRecord::Schema[8.1].define(version: 2026_03_09_021908) do
  create_table "pipeline_sessions", force: :cascade do |t|
    t.string "branch_name"
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.text "feature_request", null: false
    t.integer "github_pr_number"
    t.string "github_pr_url"
    t.string "github_repo"
    t.datetime "started_at"
    t.string "status", default: "pending", null: false
    t.string "target_repo_path", null: false
    t.integer "total_attempts", default: 0
    t.integer "total_cost_cents", default: 0
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["user_id"], name: "index_pipeline_sessions_on_user_id"
  end

  create_table "pipeline_steps", force: :cascade do |t|
    t.integer "attempt_number", default: 1, null: false
    t.string "coder_instance"
    t.string "commit_sha"
    t.datetime "completed_at"
    t.integer "cost_cents", default: 0
    t.datetime "created_at", null: false
    t.integer "duration_seconds"
    t.integer "input_tokens", default: 0
    t.string "model_used"
    t.text "notes"
    t.text "output"
    t.integer "output_tokens", default: 0
    t.integer "pipeline_session_id", null: false
    t.string "role", null: false
    t.datetime "started_at"
    t.string "status", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.index ["pipeline_session_id", "role", "attempt_number"], name: "idx_on_pipeline_session_id_role_attempt_number_b4a3824fac"
    t.index ["pipeline_session_id"], name: "index_pipeline_steps_on_pipeline_session_id"
  end

  create_table "sessions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "ip_address"
    t.datetime "updated_at", null: false
    t.string "user_agent"
    t.integer "user_id", null: false
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "email_address", null: false
    t.string "password_digest", null: false
    t.datetime "updated_at", null: false
    t.index ["email_address"], name: "index_users_on_email_address", unique: true
  end

  add_foreign_key "pipeline_sessions", "users"
  add_foreign_key "pipeline_steps", "pipeline_sessions"
  add_foreign_key "sessions", "users"
end
