class PipelineStep < ApplicationRecord
  belongs_to :pipeline_session

  ROLES = %w[planner standards_enforcer coder reviewer test_writer troubleshooter coordinator].freeze
  CODER_INSTANCES = %w[coder_a coder_b coder_c].freeze

  enum :status, {
    pending: "pending",
    running: "running",
    approved: "approved",
    rejected: "rejected",
    passed: "passed",
    failed: "failed"
  }

  validates :role, presence: true, inclusion: { in: ROLES }
  validates :attempt_number, presence: true, numericality: { greater_than: 0 }

  def parsed_output
    return {} if output.blank?
    JSON.parse(output)
  rescue JSON::ParserError
    { raw: output }
  end

  def cost_dollars
    cost_cents / 100.0
  end

  def mark_running!
    update!(status: :running, started_at: Time.current)
  end

  def mark_completed!(status:, output: nil, notes: nil, commit_sha: nil, tokens: {})
    update!(
      status: status,
      output: output&.to_json,
      notes: notes,
      commit_sha: commit_sha,
      completed_at: Time.current,
      duration_seconds: started_at ? (Time.current - started_at).to_i : nil,
      input_tokens: tokens[:input] || 0,
      output_tokens: tokens[:output] || 0,
      cost_cents: tokens[:cost_cents] || 0
    )
  end
end
