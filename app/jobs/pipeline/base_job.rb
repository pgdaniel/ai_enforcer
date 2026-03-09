module Pipeline
  class BaseJob < ApplicationJob
    queue_as :pipeline

    private

    def claude
      @claude ||= Pipeline::ClaudeClient.new
    end

    def log_step(step, result)
      step.mark_completed!(
        status: result[:status],
        output: result[:output],
        notes: result[:notes],
        commit_sha: result[:commit_sha],
        tokens: {
          input: result[:input_tokens] || 0,
          output: result[:output_tokens] || 0,
          cost_cents: result[:cost_cents] || 0
        }
      )
      session = step.pipeline_session
      session.increment!(:total_cost_cents, result[:cost_cents] || 0)

      git_service = GitService.new(repo_path: session.target_repo_path, session: session.reload)
      git_service.update_session_log(step.reload)
    rescue => e
      Rails.logger.error("Failed to update session.yml: #{e.message}")
    end

    def broadcast_update(session)
      Turbo::StreamsChannel.broadcast_replace_to(
        "pipeline_session_#{session.id}",
        target: "pipeline_session_#{session.id}",
        partial: "pipeline_sessions/session",
        locals: { session: session.reload }
      )
    end

    def parse_json_response(content)
      json_str = content.match(/```json\n?(.*?)\n?```/m)&.captures&.first || content
      JSON.parse(json_str)
    rescue JSON::ParserError
      { "error" => "Failed to parse JSON", "raw" => content }
    end

    def extract_files_from_response(content)
      files = {}
      content.scan(/^## (.+?)\n```(?:ruby|erb|yaml|javascript|js|css)?\n(.*?)```/m) do |path, code|
        files[path.strip] = code
      end
      files
    end

    def write_files_to_repo(files, repo_path)
      files.each do |relative_path, content|
        full_path = File.join(repo_path, relative_path)
        FileUtils.mkdir_p(File.dirname(full_path))
        File.write(full_path, content)
      end
    end

    def load_spec(session)
      spec_path = File.join(session.target_repo_path, ".pipeline", "pipeline_spec.yml")
      File.read(spec_path)
    rescue Errno::ENOENT
      raise "Pipeline spec not found at #{spec_path}"
    end
  end
end
