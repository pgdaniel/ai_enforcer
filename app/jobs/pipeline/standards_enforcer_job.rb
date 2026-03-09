module Pipeline
  class StandardsEnforcerJob < BaseJob
    def perform(session_id, mode:)
      session = PipelineSession.find(session_id)
      step = session.pipeline_steps.create!(
        role: "standards_enforcer",
        attempt_number: session.pipeline_steps.where(role: "standards_enforcer").count + 1,
        model_used: ClaudeClient::HAIKU,
        status: "running",
        started_at: Time.current
      )

      spec_yaml = load_spec(session)

      if mode == "spec"
        session.update!(status: :enforcing_spec)
        prompt = Prompts.standards_enforcer_spec(spec_yaml: spec_yaml)
      else
        session.update!(status: :enforcing_code)
        git_service = GitService.new(repo_path: session.target_repo_path, session: session)
        last_coder = session.pipeline_steps.where(role: "coder").order(:created_at).last
        files_content = last_coder&.commit_sha ?
          git_service.diff("#{last_coder.commit_sha}^", last_coder.commit_sha) :
          "No coder commit found"
        prompt = Prompts.standards_enforcer_code(files_content: files_content, spec_yaml: spec_yaml)
      end

      broadcast_update(session)

      result = claude.complete(
        model: ClaudeClient::HAIKU,
        system: prompt[:system],
        messages: prompt[:messages]
      )

      review = parse_json_response(result[:content])
      approved = review["decision"] == "approved"

      git_service = GitService.new(repo_path: session.target_repo_path, session: session)
      git_service.write_pipeline_file("standards_review_#{mode}_#{step.attempt_number}.yml", review.to_yaml)

      if approved && mode == "spec" && review["corrected_spec"].present?
        git_service.write_pipeline_file("pipeline_spec.yml", review["corrected_spec"])
      end

      decision_label = approved ? "#{mode}-approved" : "#{mode}-rejected"
      commit_sha = git_service.commit(
        role: "STANDARDS",
        attempt: step.attempt_number,
        description: "#{decision_label}: #{review['summary']&.first(60)}"
      )

      log_step(step, {
        status: approved ? :approved : :rejected,
        output: review,
        notes: review["summary"],
        commit_sha: commit_sha,
        input_tokens: result[:input_tokens],
        output_tokens: result[:output_tokens],
        cost_cents: result[:cost_cents]
      })

      broadcast_update(session)

      if approved
        if mode == "spec"
          CoderJob.perform_later(session_id, coder_instance: session.current_coder_instance)
        else
          ReviewerJob.perform_later(session_id)
        end
      else
        if mode == "spec"
          PlannerJob.perform_later(session_id)
        else
          CoderJob.perform_later(session_id, coder_instance: session.current_coder_instance)
        end
      end
    rescue => e
      step&.mark_completed!(status: :failed, notes: e.message)
      session.update!(status: :failed)
      Rails.logger.error("StandardsEnforcerJob failed: #{e.message}")
    end
  end
end
