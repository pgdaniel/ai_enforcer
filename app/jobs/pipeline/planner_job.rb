module Pipeline
  class PlannerJob < BaseJob
    def perform(session_id)
      session = PipelineSession.find(session_id)
      step = session.pipeline_steps.create!(
        role: "planner",
        attempt_number: session.pipeline_steps.where(role: "planner").count + 1,
        model_used: ClaudeClient::OPUS,
        status: "running",
        started_at: Time.current
      )

      session.update!(status: :planning)
      broadcast_update(session)

      prompt = Prompts.planner(feature_request: session.feature_request)
      result = claude.complete_with_thinking(
        model: ClaudeClient::OPUS,
        system: prompt[:system],
        messages: prompt[:messages],
        thinking_budget: 8000
      )

      spec_yaml = result[:content].match(/```yaml\n?(.*?)\n?```/m)&.captures&.first
      raise "Planner did not output a valid YAML spec" if spec_yaml.blank?

      git_service = GitService.new(repo_path: session.target_repo_path, session: session)
      git_service.write_pipeline_file("pipeline_spec.yml", spec_yaml)
      commit_sha = git_service.commit(
        role: "PLANNER",
        attempt: step.attempt_number,
        description: "spec: #{session.feature_request.first(60)}"
      )

      log_step(step, {
        status: :passed,
        output: { spec_yaml: spec_yaml },
        notes: "Spec generated for: #{session.feature_request.first(100)}",
        commit_sha: commit_sha,
        input_tokens: result[:input_tokens],
        output_tokens: result[:output_tokens],
        cost_cents: result[:cost_cents]
      })

      broadcast_update(session)
      StandardsEnforcerJob.perform_later(session_id, mode: "spec")
    rescue => e
      step&.mark_completed!(status: :failed, notes: e.message)
      session.update!(status: :failed)
      Rails.logger.error("PlannerJob failed for session #{session_id}: #{e.message}")
    end
  end
end
