module Pipeline
  class ClaudeClient
    OPUS   = "claude-opus-4-6"
    SONNET = "claude-sonnet-4-6"
    HAIKU  = "claude-haiku-4-5-20251001"

    # Cost per million tokens in cents
    COSTS = {
      OPUS   => { input: 1500, output: 7500 },
      SONNET => { input: 300,  output: 1500 },
      HAIKU  => { input: 25,   output: 125  }
    }.freeze

    def initialize
      @client = Anthropic::Client.new(api_key: ENV.fetch("ANTHROPIC_API_KEY"))
    end

    def complete(model:, system:, messages:, max_tokens: 8192)
      started_at = Time.current

      response = @client.messages(
        model: model,
        max_tokens: max_tokens,
        system: system,
        messages: messages
      )

      {
        content: extract_text(response),
        input_tokens: response.usage.input_tokens,
        output_tokens: response.usage.output_tokens,
        cost_cents: calculate_cost(model, response.usage.input_tokens, response.usage.output_tokens),
        duration_seconds: (Time.current - started_at).to_i,
        model: model
      }
    end

    def complete_with_thinking(model:, system:, messages:, thinking_budget: 10000, max_tokens: 16000)
      started_at = Time.current

      response = @client.messages(
        model: model,
        max_tokens: max_tokens,
        system: system,
        messages: messages,
        thinking: { type: "enabled", budget_tokens: thinking_budget }
      )

      {
        content: extract_text(response),
        thinking: extract_thinking(response),
        input_tokens: response.usage.input_tokens,
        output_tokens: response.usage.output_tokens,
        cost_cents: calculate_cost(model, response.usage.input_tokens, response.usage.output_tokens),
        duration_seconds: (Time.current - started_at).to_i,
        model: model
      }
    end

    private

    def extract_text(response)
      response.content
        .select { |block| block.type == "text" }
        .map(&:text)
        .join("\n")
    end

    def extract_thinking(response)
      response.content
        .select { |block| block.type == "thinking" }
        .map(&:thinking)
        .join("\n")
    end

    def calculate_cost(model, input_tokens, output_tokens)
      rates = COSTS.fetch(model, { input: 0, output: 0 })
      ((input_tokens * rates[:input]) + (output_tokens * rates[:output])) / 1_000_000
    end
  end
end
