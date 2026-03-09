module Pipeline
  class GitHubService
    PIPELINE_COMPLETE_LABEL = "pipeline-complete"
    PIPELINE_ESCALATED_LABEL = "pipeline-escalated"
    NEEDS_HUMAN_LABEL = "needs-human"
    AUTO_GENERATED_LABEL = "auto-generated"

    def initialize(repo:)
      @repo = repo
      @client = Octokit::Client.new(access_token: ENV.fetch("GITHUB_TOKEN"))
    end

    def create_draft_pr(branch:, title:, body:)
      pr = @client.create_pull_request(
        @repo,
        "main",
        branch,
        title,
        body,
        draft: true
      )
      add_label(pr.number, AUTO_GENERATED_LABEL)
      { number: pr.number, url: pr.html_url }
    end

    def post_comment(pr_number, body)
      @client.add_comment(@repo, pr_number, body)
    end

    def update_pr_body(pr_number, body)
      @client.update_pull_request(@repo, pr_number, body: body)
    end

    def mark_ready_for_review(pr_number)
      @client.update_pull_request(@repo, pr_number, draft: false)
      add_label(pr_number, PIPELINE_COMPLETE_LABEL)
    end

    def escalate_pr(pr_number)
      pr = @client.pull_request(@repo, pr_number)
      @client.update_pull_request(@repo, pr_number, title: "[NEEDS HUMAN] #{pr.title}")
      add_label(pr_number, PIPELINE_ESCALATED_LABEL)
      add_label(pr_number, NEEDS_HUMAN_LABEL)
    end

    def ensure_labels_exist
      [PIPELINE_COMPLETE_LABEL, PIPELINE_ESCALATED_LABEL, NEEDS_HUMAN_LABEL, AUTO_GENERATED_LABEL].each do |label|
        @client.label(@repo, label)
      rescue Octokit::NotFound
        @client.add_label(@repo, label, "0075ca")
      end
    end

    private

    def add_label(pr_number, label)
      @client.add_labels_to_an_issue(@repo, pr_number, [label])
    rescue Octokit::UnprocessableEntity
      nil
    end
  end
end
