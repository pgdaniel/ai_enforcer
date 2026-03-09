module Pipeline
  class CoordinatorJob < BaseJob
    MAX_STRIKES_PER_CODER = 3
    CODER_INSTANCES = %w[coder_a coder_b coder_c].freeze

    def perform(session_id, action:)
      @session = PipelineSession.find(session_id)

      case action
      when "start"               then handle_start
      when "run_tests"           then handle_run_tests
      when "post_troubleshooter" then handle_post_troubleshooter
      end
    rescue => e
      Rails.logger.error("CoordinatorJob failed: #{e.message}\n#{e.backtrace.first(5).join("\n")}")
    end

    private

    def handle_start
      @session.update!(status: :planning, started_at: Time.current)

      git_service = GitService.new(repo_path: @session.target_repo_path, session: @session)
      branch_name = git_service.create_pipeline_branch
      @session.update!(branch_name: branch_name)

      if @session.github_repo.present?
        begin
          github = GitHubService.new(repo: @session.github_repo)
          github.ensure_labels_exist
          pr = github.create_draft_pr(
            branch: branch_name,
            title: "feat: #{@session.feature_request.first(60)}",
            body: initial_pr_body
          )
          @session.update!(github_pr_number: pr[:number], github_pr_url: pr[:url])
        rescue => e
          Rails.logger.error("GitHub PR creation failed: #{e.message}")
        end
      end

      broadcast_update(@session)
      PlannerJob.perform_later(@session.id)
    end

    def handle_run_tests
      test_output, success = run_tests
      record_coordinator_step(test_output: test_output, tests_passed: success)

      comment = success ? "✅ All tests passed! Pipeline complete." : "❌ Tests failed.\n```\n#{test_output.last(2000)}\n```"
      post_github_comment(comment)

      success ? handle_success(test_output) : handle_test_failure(test_output)
    end

    def handle_post_troubleshooter
      diagnosis = @session.pipeline_steps.where(role: "troubleshooter").order(:created_at).last&.parsed_output
      return unless diagnosis

      if diagnosis["is_spec_problem"]
        escalate_to_human("Troubleshooter identified a spec-level problem: #{diagnosis['root_cause']}")
        return
      end

      if all_coders_exhausted?
        escalate_to_human("All 3 coders exhausted (#{@session.total_coder_attempts} total attempts). Final diagnosis: #{diagnosis['root_cause']}")
      else
        CoderJob.perform_later(@session.id, coder_instance: @session.current_coder_instance)
      end
    end

    def handle_success(test_output)
      @session.update!(status: :completed, completed_at: Time.current)

      commit_final_session_log(label: "tests-passed")

      if @session.github_pr_number.present?
        github = GitHubService.new(repo: @session.github_repo)
        github.update_pr_body(@session.github_pr_number, success_pr_body)
        github.mark_ready_for_review(@session.github_pr_number)
      end

      broadcast_update(@session)
    end

    def handle_test_failure(test_output)
      current_coder = @session.current_coder_instance
      current_strikes = @session.pipeline_steps
        .where(role: "coder", coder_instance: current_coder)
        .count

      if current_strikes >= MAX_STRIKES_PER_CODER
        TroubleshooterJob.perform_later(@session.id)
      else
        CoderJob.perform_later(@session.id, coder_instance: current_coder)
      end
    end

    def all_coders_exhausted?
      CODER_INSTANCES.all? do |instance|
        @session.pipeline_steps.where(role: "coder", coder_instance: instance).count >= MAX_STRIKES_PER_CODER
      end
    end

    def escalate_to_human(reason)
      @session.update!(status: :escalated, completed_at: Time.current)

      commit_final_session_log(label: "escalated")

      if @session.github_pr_number.present?
        github = GitHubService.new(repo: @session.github_repo)
        github.escalate_pr(@session.github_pr_number)
        github.update_pr_body(@session.github_pr_number, escalation_pr_body(reason))
        post_github_comment("⚠️ **Pipeline escalated to human review**\n\nReason: #{reason}")
      end

      broadcast_update(@session)
    end

    def commit_final_session_log(label:)
      coordinator_attempt = @session.pipeline_steps.where(role: "coordinator").count
      git_service = GitService.new(repo_path: @session.target_repo_path, session: @session.reload)
      git_service.commit(
        role: "COORDINATOR",
        attempt: coordinator_attempt,
        description: "#{label}: #{@session.feature_request.first(50)}"
      )
    rescue => e
      Rails.logger.error("Failed to commit final session log: #{e.message}")
    end

    def run_tests
      result = `cd #{@session.target_repo_path.shellescape} && bin/rails test 2>&1`
      [result, $?.success?]
    rescue => e
      ["Error running tests: #{e.message}", false]
    end

    def record_coordinator_step(test_output:, tests_passed:)
      @session.pipeline_steps.create!(
        role: "coordinator",
        attempt_number: @session.pipeline_steps.where(role: "coordinator").count + 1,
        status: tests_passed ? "passed" : "failed",
        output: { test_output: test_output, tests_passed: tests_passed }.to_json,
        notes: tests_passed ? "All tests passed" : "Tests failed",
        started_at: Time.current,
        completed_at: Time.current
      )
    end

    def post_github_comment(body)
      return unless @session.github_pr_number.present?
      GitHubService.new(repo: @session.github_repo).post_comment(@session.github_pr_number, body)
    rescue => e
      Rails.logger.error("Failed to post GitHub comment: #{e.message}")
    end

    def initial_pr_body
      <<~BODY
        ## Pipeline Running...

        **Feature Request:** #{@session.feature_request}

        ## Pipeline Checklist
        - [ ] Spec generated by Planner
        - [ ] Spec approved by Standards Enforcer
        - [ ] Implementation by Coder
        - [ ] Code approved by Standards Enforcer
        - [ ] Wiring verified by Reviewer
        - [ ] Tests written by Test Writer
        - [ ] All tests passing
        - [ ] Human review

        ---
        *🤖 Generated by AI Enforcer pipeline*
      BODY
    end

    def success_pr_body
      steps = @session.pipeline_steps.order(:created_at)
      <<~BODY
        ## Summary

        #{@session.feature_request}

        ## Pipeline Run
        - Duration: #{format_duration(@session.duration_seconds)}
        - Total cost: $#{"%.4f" % @session.cost_dollars}
        - Total attempts: #{@session.total_attempts}

        ## Pipeline Checklist
        - [x] Spec generated by Planner
        - [x] Spec approved by Standards Enforcer
        - [x] Implementation by Coder
        - [x] Code approved by Standards Enforcer
        - [x] Wiring verified by Reviewer
        - [x] Tests written by Test Writer
        - [x] All tests passing
        - [ ] Human review

        ## Steps
        #{steps.map { |s| "- **#{s.role.humanize}** (#{s.status}): #{s.notes}" }.join("\n")}

        ---
        *🤖 Generated by AI Enforcer — Session: #{@session.session_id_slug}*
      BODY
    end

    def escalation_pr_body(reason)
      diagnosis = @session.pipeline_steps.where(role: "troubleshooter").order(:created_at).last&.parsed_output || {}
      <<~BODY
        ## ⚠️ Pipeline Escalation — Human Input Required

        **Feature Request:** #{@session.feature_request}

        ### What Happened
        #{reason}

        ### Troubleshooter's Diagnosis
        **Root cause:** #{diagnosis["root_cause"]}
        **Recommendation:** #{diagnosis["recommendation"]}

        ### Attempt History
        | Coder | Attempts |
        |-------|----------|
        #{PipelineStep::CODER_INSTANCES.map { |ci|
          count = @session.pipeline_steps.where(role: "coder", coder_instance: ci).count
          "| #{ci} | #{count} |"
        }.join("\n")}

        ### Pipeline Checklist
        - [x] Spec generated
        - [x] Implementation attempted (#{@session.total_attempts} attempts)
        - [ ] All tests passing ← stuck here
        - [ ] Human review

        ---
        *🤖 Generated by AI Enforcer — Session: #{@session.session_id_slug}*
      BODY
    end

    def format_duration(seconds)
      return "unknown" unless seconds
      "#{(seconds / 60).to_i}m #{seconds % 60}s"
    end
  end
end
