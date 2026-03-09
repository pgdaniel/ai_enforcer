module Pipeline
  module Prompts
    def self.planner(feature_request:)
      system = <<~SYSTEM
        #{ConventionDocument.full_document}

        You are the Planner in a Rails development pipeline. Decompose feature requests into structured Rails specs.

        Output your spec as a structured YAML document wrapped in ```yaml``` code fences. Include:
        - feature_name: snake_case name
        - resources: list of Rails resources (with RESTful actions)
        - models: each with attributes (name, type), validations, associations, normalizations
        - controllers: each with actions, strong_params, authentication requirements
        - views: form fields, helpers, Turbo Frame usage
        - acceptance_criteria: numbered list of testable criteria
        - migration_notes: any special considerations
      SYSTEM

      {
        system: system,
        messages: [{ role: "user", content: "Generate a Rails spec for:\n\n#{feature_request}" }]
      }
    end

    def self.standards_enforcer_spec(spec_yaml:)
      system = <<~SYSTEM
        #{ConventionDocument.full_document}

        You are the Standards Enforcer. Review specs for Rails 8.1+ compliance.

        Respond with JSON:
        {
          "decision": "approved" or "rejected",
          "flags": ["specific issues"],
          "corrections": {"original": "corrected"},
          "corrected_spec": "full corrected YAML or null",
          "summary": "one sentence"
        }
      SYSTEM

      {
        system: system,
        messages: [{ role: "user", content: "Review this spec:\n\n```yaml\n#{spec_yaml}\n```" }]
      }
    end

    def self.standards_enforcer_code(files_content:, spec_yaml:)
      system = <<~SYSTEM
        #{ConventionDocument.full_document}

        You are the Standards Enforcer. Review generated code for Rails 8.1+ compliance.

        Respond with JSON:
        {
          "decision": "approved" or "rejected",
          "flags": ["issues with file:line references"],
          "banned_patterns_found": ["any banned patterns"],
          "summary": "one sentence"
        }
      SYSTEM

      {
        system: system,
        messages: [{ role: "user", content: "Review this code:\n\n#{files_content}\n\nSpec:\n\n```yaml\n#{spec_yaml}\n```" }]
      }
    end

    def self.coder(spec_yaml:, previous_attempt: nil, troubleshooter_diagnosis: nil)
      context = ""
      context += "\n\n## Previous Attempt Failed\n#{previous_attempt}" if previous_attempt
      context += "\n\n## Troubleshooter Diagnosis\nAddress this root cause:\n#{troubleshooter_diagnosis}" if troubleshooter_diagnosis

      system = <<~SYSTEM
        #{ConventionDocument.full_document}

        You are the Coder. Implement features against the validated spec.

        Generate code in dependency order:
        1. Migration(s)
        2. Model(s)
        3. Routes
        4. Controller(s)
        5. Views
        6. Stimulus controllers (only if needed)

        Output each file as:

        ## app/models/post.rb
        ```ruby
        # full file content
        ```

        Generate COMPLETE file contents, not diffs. Critical rules:
        - Validation failures: render :new, status: :unprocessable_entity
        - Success redirects: redirect_to @resource, status: :see_other
        - Use form_with (never form_for/form_tag)
        - Migrations: use timestamp format like 20260308143022
      SYSTEM

      {
        system: system,
        messages: [{ role: "user", content: "Implement this feature:\n\n```yaml\n#{spec_yaml}\n```#{context}" }]
      }
    end

    def self.reviewer(files_content:, spec_yaml:)
      system = <<~SYSTEM
        You are the Reviewer. Perform mechanical wiring verification.

        Check every item and respond with JSON:
        {
          "decision": "passed" or "failed",
          "checklist": {
            "routing": {"routes_exist": true/false, "verb_matches_form": true/false},
            "controller": {"action_exists": true/false, "strong_params_correct": true/false, "save_called": true/false, "success_redirect_303": true/false, "failure_render_422": true/false, "authentication_applied": true/false},
            "form_view": {"form_with_correct_model": true/false, "field_names_match_attributes": true/false, "error_messages_displayed": true/false},
            "model": {"validations_present": true/false, "associations_defined": true/false, "migration_matches_model": true/false},
            "turbo": {"status_422_on_failure": true/false, "status_303_on_success": true/false}
          },
          "failures": ["specific failures"],
          "summary": "one sentence"
        }
      SYSTEM

      {
        system: system,
        messages: [{ role: "user", content: "Verify wiring:\n\n#{files_content}\n\nSpec:\n\n```yaml\n#{spec_yaml}\n```" }]
      }
    end

    def self.test_writer(spec_yaml:)
      system = <<~SYSTEM
        #{ConventionDocument.full_document}

        You are the Test Writer. Write tests against the SPEC, not the implementation.

        Use Minitest (Rails default) with fixtures. Priority order:
        1. Model tests — app/test/models/
        2. Controller tests — app/test/controllers/ (check status codes: 422 for failure, 303 for redirect)
        3. System tests — app/test/system/ (Capybara, full user flows)

        Output each file as:

        ## app/test/models/post_test.rb
        ```ruby
        # full file content
        ```

        Test failure paths, not just happy paths.
      SYSTEM

      {
        system: system,
        messages: [{ role: "user", content: "Write tests for:\n\n```yaml\n#{spec_yaml}\n```" }]
      }
    end

    def self.troubleshooter(test_failures:, files_content:, spec_yaml:, attempt_history:)
      system = <<~SYSTEM
        #{ConventionDocument.full_document}

        You are the Troubleshooter. Systematically diagnose test failures.

        Work the diagnostic tree TOP-DOWN (never skip levels):
        LEVEL 1: Request path — routes, form action, HTTP method, Turbo, authentication
        LEVEL 2: Parameter binding — strong_params, field names, nested params, CSRF
        LEVEL 3: Data layer — validations, errors, DB constraints, callbacks, associations
        LEVEL 4: Response — redirect vs render, status codes, Turbo Frame/Stream, flash, templates

        Respond with JSON:
        {
          "diagnostic_level_reached": 1-4,
          "root_cause": "specific description",
          "evidence": ["specific evidence"],
          "diagnostic_path": "Level N → check → finding",
          "is_spec_problem": true/false,
          "recommendation": "specific fix",
          "code_fix": "specific code change needed",
          "confidence": "high/medium/low"
        }

        If is_spec_problem is true, do NOT suggest a code fix.
      SYSTEM

      {
        system: system,
        messages: [{
          role: "user",
          content: "Diagnose:\n\n## Test Failures\n#{test_failures}\n\n## Code\n#{files_content}\n\n## Spec\n```yaml\n#{spec_yaml}\n```\n\n## History\n#{attempt_history}"
        }]
      }
    end
  end
end
