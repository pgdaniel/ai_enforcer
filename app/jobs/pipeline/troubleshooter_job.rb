module Pipeline
  class TroubleshooterJob < BaseJob
    def perform(session_id)
      session = PipelineSession.find(session_id)
      step = session.pipeline_steps.create!(
        role: "troubleshooter",
        attempt_number: session.pipeline_steps.where(role: "troubleshooter").count + 1,
        model_used: ClaudeClient::OPUS,
        status: "running",
        started_at: Time.current
      )

      session.update!(status: :troubleshooting)
      broadcast_update(session)

      spec_yaml = load_spec(session)

      last_coordinator = session.pipeline_steps.where(role: "coordinator").order(:created_at).last
      test_failures = last_coordinator&.parsed_output&.dig("test_output") || "No test output recorded"

      git_service = GitService.new(repo_path: session.target_repo_path, session: session)
      files_content = begin
        git_service.diff("HEAD~10", "HEAD", path: "app/")
      rescue
        "Could not load files"
      end

      attempt_history = session.pipeline_steps.where(role: "coder").order(:created_at).map do |s|
        "#{s.coder_instance} attempt #{s.attempt_number}: #{s.status} — #{s.notes}"
      end.join("\n")

      prompt = Prompts.troubleshooter(
        test_failures: test_failures,
        files_content: files_content,
        spec_yaml: spec_yaml,
        attempt_history: attempt_history
      )

      result = claude.complete_with_thinking(
        model: ClaudeClient::OPUS,
        system: prompt[:system],
        messages: prompt[:messages],
        thinking_budget: 12000
      )

      diagnosis = parse_json_response(result[:content])

      git_service.write_pipeline_file("diagnosis_#{step.attempt_number}.yml", diagnosis.to_yaml)
      commit_sha = git_service.commit(
        role: "TROUBLESHOOTER",
        attempt: step.attempt_number,
        description: "diagnosis: #{diagnosis['root_cause']&.first(60)}"
      )

      log_step(step, {
        status: :passed,
        output: diagnosis,
        notes: "Root cause: #{diagnosis['root_cause']}",
        commit_sha: commit_sha,
        input_tokens: result[:input_tokens],
        output_tokens: result[:output_tokens],
        cost_cents: result[:cost_cents]
      })

      broadcast_update(session)
      CoordinatorJob.perform_later(session_id, action: "post_troubleshooter")
    rescue => e
      step&.mark_completed!(status: :failed, notes: e.message)
      Rails.logger.error("TroubleshooterJob failed: #{e.message}")
    end
  end
end
