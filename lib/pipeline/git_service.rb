require "open3"

module Pipeline
  class GitService
    class GitError < StandardError; end

    attr_reader :repo_path, :session

    def initialize(repo_path:, session:)
      @repo_path = repo_path
      @session = session
    end

    def create_pipeline_branch
      branch_name = "pipeline/#{session.session_id_slug}"
      git("checkout -b #{branch_name}")
      branch_name
    end

    def commit(role:, attempt:, description:, body: nil)
      message = "[#{role.upcase}][#{attempt}] #{description}"
      message += "\n\n#{body}" if body.present?

      git("add -A")

      # Check if there's anything staged
      result = git_with_output("diff --cached --quiet", allow_failure: true)
      return nil if result[:exit_code] == 0

      git("commit -m #{message.shellescape}")
      current_sha
    end

    def write_pipeline_file(relative_path, content)
      full_path = File.join(repo_path, ".pipeline", relative_path)
      FileUtils.mkdir_p(File.dirname(full_path))
      File.write(full_path, content)
    end

    def update_session_log(step)
      log_path = File.join(repo_path, ".pipeline", "session.yml")

      existing = if File.exist?(log_path)
        YAML.safe_load(File.read(log_path), symbolize_names: false) || {}
      else
        {}
      end

      existing["session"] ||= build_session_header
      existing["steps"] ||= []
      existing["escalations"] ||= []

      existing["session"]["status"] = session.status
      existing["session"]["total_attempts"] = session.total_attempts
      existing["session"]["total_cost_cents"] = session.total_cost_cents
      existing["session"]["completed_at"] = session.completed_at&.iso8601

      existing["steps"] << {
        "role" => step.role,
        "model" => step.model_used,
        "coder_instance" => step.coder_instance,
        "attempt" => step.attempt_number,
        "status" => step.status,
        "commit" => step.commit_sha,
        "duration_seconds" => step.duration_seconds,
        "input_tokens" => step.input_tokens,
        "output_tokens" => step.output_tokens,
        "cost_cents" => step.cost_cents,
        "notes" => step.notes,
        "completed_at" => step.completed_at&.iso8601
      }.compact

      FileUtils.mkdir_p(File.dirname(log_path))
      File.write(log_path, existing.to_yaml)
    end

    def current_sha
      git_with_output("rev-parse HEAD")[:output].strip
    end

    def log(n: 10)
      git_with_output("log --oneline -#{n}")[:output]
    end

    def diff(from_sha, to_sha = "HEAD", path: "app/")
      git_with_output("diff #{from_sha} #{to_sha} -- #{path}")[:output]
    end

    private

    def build_session_header
      {
        "id" => session.created_at.strftime("%Y%m%d-%H%M%S"),
        "feature" => session.feature_request,
        "branch" => session.branch_name,
        "status" => session.status,
        "started_at" => session.started_at&.iso8601,
        "completed_at" => session.completed_at&.iso8601,
        "total_attempts" => session.total_attempts,
        "total_cost_cents" => session.total_cost_cents,
        "github_pr_number" => session.github_pr_number,
        "github_pr_url" => session.github_pr_url
      }.compact
    end

    def git(command)
      result = git_with_output(command)
      raise GitError, "Git command failed: git #{command}\n#{result[:output]}" unless result[:success]
      result[:output]
    end

    def git_with_output(command, allow_failure: false)
      stdout, stderr, status = Open3.capture3("git #{command}", chdir: repo_path)
      output = [stdout, stderr].reject(&:blank?).join("\n")
      success = status.success?

      raise GitError, "Git command failed: git #{command}\n#{output}" if !success && !allow_failure

      { output: output, exit_code: status.exitstatus, success: success }
    end
  end
end
