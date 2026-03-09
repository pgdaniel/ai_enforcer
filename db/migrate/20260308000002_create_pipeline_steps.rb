class CreatePipelineSteps < ActiveRecord::Migration[8.1]
  def change
    create_table :pipeline_steps do |t|
      t.references :pipeline_session, null: false, foreign_key: true
      t.string :role, null: false
      t.string :coder_instance
      t.integer :attempt_number, null: false, default: 1
      t.string :status, null: false, default: "pending"
      t.string :model_used
      t.integer :input_tokens, default: 0
      t.integer :output_tokens, default: 0
      t.integer :cost_cents, default: 0
      t.integer :duration_seconds
      t.text :output
      t.text :notes
      t.string :commit_sha
      t.datetime :started_at
      t.datetime :completed_at

      t.timestamps
    end

    add_index :pipeline_steps, [:pipeline_session_id, :role, :attempt_number]
  end
end
