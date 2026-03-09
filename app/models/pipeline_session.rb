class PipelineSession < ApplicationRecord
  belongs_to :user
  has_many :pipeline_steps, dependent: :destroy

  enum :status, {
    pending: "pending",
    planning: "planning",
    enforcing_spec: "enforcing_spec",
    coding: "coding",
    enforcing_code: "enforcing_code",
    reviewing: "reviewing",
    testing: "testing",
    troubleshooting: "troubleshooting",
    completed: "completed",
    escalated: "escalated",
    failed: "failed"
  }

  validates :feature_request, presence: true
  validates :target_repo_path, presence: true
  validates :status, presence: true

  normalizes :target_repo_path, with: -> { _1.strip }
  normalizes :github_repo, with: -> { _1&.strip&.downcase }

  def cost_dollars
    total_cost_cents / 100.0
  end

  def duration_seconds
    return nil unless started_at
    ((completed_at || Time.current) - started_at).to_i
  end

  def coder_strikes
    pipeline_steps.where(role: "coder").group(:coder_instance).count
  end

  def current_coder_instance
    strikes = coder_strikes
    if strikes.fetch("coder_a", 0) < 3
      "coder_a"
    elsif strikes.fetch("coder_b", 0) < 3
      "coder_b"
    else
      "coder_c"
    end
  end

  def total_coder_attempts
    pipeline_steps.where(role: "coder").count
  end

  def feature_slug
    feature_request.downcase.gsub(/[^a-z0-9]+/, "-").first(40).chomp("-")
  end

  def session_id_slug
    "#{feature_slug}/#{created_at.strftime("%Y%m%d-%H%M%S")}"
  end
end
