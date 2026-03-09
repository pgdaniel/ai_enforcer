module Pipeline
  class TestWriterJob < BaseJob
    def perform(session_id)
      session = PipelineSession.find(session_id)
      step = session.pipeline_steps.create!(
        role: "test_writer",
        attempt_number: session.pipeline_steps.where(role: "test_writer").count + 1,
        model_used: ClaudeClient::SONNET,
        status: "running",
        started_at: Time.current
      )

      session.update!(status: :testing)
      broadcast_update(session)

      spec_yaml = load_spec(session)
      prompt = Prompts.test_writer(spec_yaml: spec_yaml)

      result = claude.complete(
        model: ClaudeClient::SONNET,
        system: prompt[:system],
        messages: prompt[:messages],
        max_tokens: 12288
      )

      files = extract_files_from_response(result[:content])
      write_files_to_repo(files, session.target_repo_path)

      git_service = GitService.new(repo_path: session.target_repo_path, session: session)
      commit_sha = git_service.commit(
        role: "TEST-WRITER",
        attempt: step.attempt_number,
        description: "tests: #{files.keys.count} test files"
      )

      log_step(step, {
        status: :passed,
        output: { files_generated: files.keys },
        notes: "Generated #{files.keys.count} test files",
        commit_sha: commit_sha,
        input_tokens: result[:input_tokens],
        output_tokens: result[:output_tokens],
        cost_cents: result[:cost_cents]
      })

      broadcast_update(session)
      CoordinatorJob.perform_later(session_id, action: "run_tests")
    rescue => e
      step&.mark_completed!(status: :failed, notes: e.message)
      session.update!(status: :failed)
      Rails.logger.error("TestWriterJob failed: #{e.message}")
    end
  end
end
