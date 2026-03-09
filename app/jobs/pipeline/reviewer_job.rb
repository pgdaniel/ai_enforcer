module Pipeline
  class ReviewerJob < BaseJob
    def perform(session_id)
      session = PipelineSession.find(session_id)
      step = session.pipeline_steps.create!(
        role: "reviewer",
        attempt_number: session.pipeline_steps.where(role: "reviewer").count + 1,
        model_used: ClaudeClient::HAIKU,
        status: "running",
        started_at: Time.current
      )

      session.update!(status: :reviewing)
      broadcast_update(session)

      spec_yaml = load_spec(session)
      git_service = GitService.new(repo_path: session.target_repo_path, session: session)
      last_coder = session.pipeline_steps.where(role: "coder").order(:created_at).last
      files_content = last_coder&.commit_sha ?
        git_service.diff("#{last_coder.commit_sha}^", last_coder.commit_sha) :
        "No coder commit found"

      prompt = Prompts.reviewer(files_content: files_content, spec_yaml: spec_yaml)
      result = claude.complete(
        model: ClaudeClient::HAIKU,
        system: prompt[:system],
        messages: prompt[:messages]
      )

      review = parse_json_response(result[:content])
      passed = review["decision"] == "passed"

      git_service.write_pipeline_file("review_checklist_#{step.attempt_number}.yml", review.to_yaml)
      commit_sha = git_service.commit(
        role: "REVIEWER",
        attempt: step.attempt_number,
        description: passed ? "wiring-check: passed" : "wiring-check: #{review['failures']&.count || 0} failures"
      )

      log_step(step, {
        status: passed ? :passed : :failed,
        output: review,
        notes: review["summary"],
        commit_sha: commit_sha,
        input_tokens: result[:input_tokens],
        output_tokens: result[:output_tokens],
        cost_cents: result[:cost_cents]
      })

      broadcast_update(session)

      if passed
        TestWriterJob.perform_later(session_id)
      else
        CoderJob.perform_later(session_id, coder_instance: session.current_coder_instance)
      end
    rescue => e
      step&.mark_completed!(status: :failed, notes: e.message)
      session.update!(status: :failed)
      Rails.logger.error("ReviewerJob failed: #{e.message}")
    end
  end
end
