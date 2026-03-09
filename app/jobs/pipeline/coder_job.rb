module Pipeline
  class CoderJob < BaseJob
    CODER_MODELS = {
      "coder_a" => ClaudeClient::SONNET,
      "coder_b" => ClaudeClient::SONNET,
      "coder_c" => ClaudeClient::SONNET
    }.freeze

    def perform(session_id, coder_instance:)
      session = PipelineSession.find(session_id)
      model = CODER_MODELS[coder_instance]
      attempt_number = session.pipeline_steps.where(role: "coder", coder_instance: coder_instance).count + 1

      step = session.pipeline_steps.create!(
        role: "coder",
        coder_instance: coder_instance,
        attempt_number: attempt_number,
        model_used: model,
        status: "running",
        started_at: Time.current
      )

      session.update!(status: :coding, total_attempts: session.total_attempts + 1)
      broadcast_update(session)

      spec_yaml = load_spec(session)

      last_failure = session.pipeline_steps
        .where(role: "coder", coder_instance: coder_instance)
        .order(:created_at).last
      previous_attempt = last_failure ? "Previous attempt notes: #{last_failure.notes}" : nil

      last_diagnosis = session.pipeline_steps.where(role: "troubleshooter").order(:created_at).last
      troubleshooter_diagnosis = last_diagnosis&.parsed_output&.dig("recommendation")

      prompt = Prompts.coder(
        spec_yaml: spec_yaml,
        previous_attempt: previous_attempt,
        troubleshooter_diagnosis: troubleshooter_diagnosis
      )

      result = claude.complete(
        model: model,
        system: prompt[:system],
        messages: prompt[:messages],
        max_tokens: 16384
      )

      files = extract_files_from_response(result[:content])
      raise "Coder produced no files" if files.empty?

      write_files_to_repo(files, session.target_repo_path)

      git_service = GitService.new(repo_path: session.target_repo_path, session: session)
      commit_sha = git_service.commit(
        role: "CODER-#{coder_instance.upcase}",
        attempt: attempt_number,
        description: "implement feature (#{files.keys.count} files)"
      )

      log_step(step, {
        status: :passed,
        output: { files_generated: files.keys },
        notes: "Generated #{files.keys.count} files: #{files.keys.first(3).join(", ")}",
        commit_sha: commit_sha,
        input_tokens: result[:input_tokens],
        output_tokens: result[:output_tokens],
        cost_cents: result[:cost_cents]
      })

      broadcast_update(session)
      StandardsEnforcerJob.perform_later(session_id, mode: "code")
    rescue => e
      step&.mark_completed!(status: :failed, notes: e.message)
      session.update!(status: :failed)
      Rails.logger.error("CoderJob failed: #{e.message}")
    end
  end
end
