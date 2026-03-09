module Pipeline
  module ConventionDocument
    RAILS_VERSION = "8.1"

    REQUIRED_PATTERNS = <<~CONVENTIONS
      # Rails 8.1+ Convention Reference — HARD CONSTRAINTS

      ## REQUIRED PATTERNS

      | Category | Required | Banned |
      |----------|----------|--------|
      | Authentication | `bin/rails generate authentication` (built-in) | Devise, Clearance, Sorcery |
      | JavaScript | Importmaps | Webpack, esbuild, jsbundling-rails, Node.js |
      | Assets | Propshaft | Sprockets, sass-rails, coffee-rails |
      | Background Jobs | Solid Queue | Sidekiq, DelayedJob, Resque (unless justified) |
      | Caching | Solid Cache | Redis cache store (unless justified) |
      | WebSockets | Solid Cable | Redis adapter for Action Cable |
      | Deployment | Kamal + Thruster | Capistrano, Heroku buildpacks |
      | Frontend UX | Turbo Drive + Frames + Streams | remote: true, UJS, jQuery, data-remote |
      | JS Behavior | Stimulus controllers | jQuery plugins, inline JS, custom frameworks |
      | CSS | Propshaft with plain CSS or cssbundling | sass-rails, Sprockets directives |

      ## REQUIRED CONVENTIONS

      - Associations: `has_many :through` over `has_and_belongs_to_many`
      - N+1 Prevention: `strict_loading!` in models or `.strict_loading` on queries
      - Attribute Normalization: `normalizes :email, with: -> { _1.strip.downcase }`
      - Token Generation: `generates_token_for :email_verification`
      - Current Attributes: `Current.user` pattern via `ActiveSupport::CurrentAttributes`
      - Form Submissions: `form_with` (NEVER `form_for` or `form_tag`)
      - Turbo Compatibility: `respond_to` with `turbo_stream` format OR `status: :unprocessable_entity` on validation failure
      - Database: SQLite (Rails 8 default) or PostgreSQL
      - Enum: `enum :status, { draft: 0, published: 1 }` (symbol as first arg, hash syntax)

      ## TURBO-SPECIFIC RULES (Critical — most common source of bugs)

      - Form validation failures MUST return `status: :unprocessable_entity` (422)
      - Successful create/update should redirect with `status: :see_other` (303)
      - Use `turbo_frame_tag` to scope partial page updates
      - Use `turbo_stream` responses for actions beyond simple replacement
      - Flash messages need Turbo Stream or a Turbo Frame to update dynamically

      ## BANNED PATTERNS (Hard reject, no exceptions)

      - jQuery or jquery-rails gem
      - remote: true or data-remote attributes
      - Webpacker or webpacker gem
      - coffee-rails or .coffee files
      - sass-rails with Sprockets pipeline
      - require_tree / require_self (Sprockets directives)
      - Devise (unless migrating legacy app)
      - render json: for HTML apps (use Turbo instead)
      - protect_from_forgery skip (CSRF must stay enabled)
      - form_for or form_tag (use form_with)
      - has_and_belongs_to_many (use has_many :through)
    CONVENTIONS

    SYSTEM_PREAMBLE = <<~PREAMBLE
      You are part of an automated Rails development pipeline. Your training knowledge may be outdated.

      CRITICAL: If your training knowledge conflicts with the provided reference material, the reference material is correct. Always prefer the provided Rails 8.1+ conventions over your own knowledge.

      Current Rails version: #{RAILS_VERSION}
    PREAMBLE

    def self.full_document
      "#{SYSTEM_PREAMBLE}\n\n#{REQUIRED_PATTERNS}"
    end
  end
end
