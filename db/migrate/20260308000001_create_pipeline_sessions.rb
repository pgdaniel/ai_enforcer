class CreatePipelineSessions < ActiveRecord::Migration[8.1]
  def change
    create_table :pipeline_sessions do |t|
      t.references :user, null: false, foreign_key: true
      t.text :feature_request, null: false
      t.string :status, null: false, default: "pending"
      t.string :branch_name
      t.string :target_repo_path, null: false
      t.string :github_repo
      t.integer :github_pr_number
      t.string :github_pr_url
      t.integer :total_attempts, default: 0
      t.integer :total_cost_cents, default: 0
      t.datetime :started_at
      t.datetime :completed_at

      t.timestamps
    end
  end
end
