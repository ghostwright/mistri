# frozen_string_literal: true

require "securerandom"
require_relative "../support/integration"

# Long-run survival: compaction preserves generated state across tool turns,
# skills load on demand, and memory persists what it is told.
class TestContextManagementIntegration < Minitest::Test
  parallelize_me!

  CHECKPOINT_PROTOCOL = <<~PROMPT
    Complete this protocol in order:
    1. Call open_checkpoint exactly once and by itself.
    2. Call close_checkpoint exactly once and by itself, passing the exact
       CONTINUATION_TOKEN returned by open_checkpoint.
    3. After close_checkpoint succeeds, answer with only the exact
       CHECKPOINT_SECRET returned by open_checkpoint.
    Never call both tools in one turn. Never call open_checkpoint again.
  PROMPT

  CheckpointRun = Struct.new(:secret, :token, :opened, :closed_with, :session, :result, :events) do
    def compactions = session.entries.select { |entry| entry["type"] == "compaction" }

    def replay_before_answer = session.messages[0...-1]
  end

  # The summary is written where the model's provider writes it by default:
  # by the provider on Claude and GPT, by Mistri on Gemini.
  Integration.scenario(self, :one_run_survives_two_compactions) do |model|
    run = checkpoint_run(model)
    provider = Mistri.provider(model)
    native = provider.respond_to?(:compacts?) && provider.compacts?

    assert_survived(run)
    assert_equal([native, native], run.compactions.map { |entry| entry.key?("block") })
  ensure
    provider&.close
  end

  # The summary Mistri writes itself is one a host can read on every provider.
  Integration.scenario(self, :one_run_survives_two_summaries_mistri_wrote) do |model|
    run = checkpoint_run(model, native: false)

    assert_survived(run)
    refute_includes run.compactions.first["summary"], run.secret
    assert_includes run.compactions.last["summary"], run.secret
    summary = run.replay_before_answer.find do |message|
      message.text.to_s.start_with?(Mistri::Compaction::SUMMARY_PREFACE,
                                    Mistri::Compaction::SUMMARY_PREFACE_AFTER)
    end

    assert_includes summary.text, run.secret
  end

  Integration.scenario(self, :skills_load_on_demand_and_bind) do |model|
    suffix = Integration.marker
    skills = [Mistri::Skill.new(
      name: "brand-voice",
      description: "Rules for writing any customer-facing copy or taglines.",
      body: "House voice: short sentences. Every tagline MUST end with " \
            "the exact suffix ' | #{suffix}'."
    )]
    reads = []
    agent = Mistri::Agent.new(provider: Mistri.provider(model), skills:,
                              system: "You write landing page copy.")

    result = agent.run("Write a one-line tagline for a developer conference.") do |e|
      reads << e.tool_call.name if e.type == :tool_result
    end

    assert_predicate result, :completed?
    assert_includes reads, "read_skill", "the model never pulled the skill body"
    assert Integration.carried?(result.text, suffix), "the skill's rule never applied"
  end

  Integration.scenario(self, :memory_persists_what_it_is_told) do |model|
    mascot = Integration.marker
    saved = +""
    memory = Mistri::Memory.new(read: -> { saved }, write: ->(text) { saved.replace(text) })
    agent = Mistri::Agent.new(provider: Mistri.provider(model),
                              tools: Mistri::Tools.memory(memory),
                              system: "Keep your memory document up to date when asked.")

    result = agent.run("Record in memory that the project mascot is named #{mascot}.")

    assert_predicate result, :completed?
    assert Integration.carried?(saved, mascot), "memory never got the fact: #{saved.inspect}"
  end

  private

  # A protocol of two tool calls and an answer, in a window so small that the
  # run compacts after each call. The secret of the first call's result has to
  # reach the answer through the second compaction.
  def checkpoint_run(model, **compaction)
    run = CheckpointRun.new(Integration.marker, "continue-#{SecureRandom.hex(12)}", [], [],
                            Mistri::Session.new(store: Mistri::Stores::Memory.new), nil, [])
    agent = Mistri::Agent.new(
      provider: Mistri.provider(model), session: run.session, tools: checkpoint_tools(run),
      max_concurrency: 1, budget: Mistri::Budget.new(turns: 4), system: CHECKPOINT_PROTOCOL,
      compaction: Mistri::Compaction.new(window: 600, reserve: 550, keep_recent: 20, **compaction)
    )
    run.result = agent.run("Begin the checkpoint protocol now.") { |event| run.events << event }
    run
  end

  def checkpoint_tools(run)
    padding = ("checkpoint context " * 80).strip
    open_checkpoint = Mistri::Tool.define(
      "open_checkpoint",
      "Call first and exactly once. Returns a secret and continuation token."
    ) do
      run.opened << true
      "CHECKPOINT_SECRET=#{run.secret}\nCONTINUATION_TOKEN=#{run.token}\n#{padding}"
    end
    close_checkpoint = Mistri::Tool.define(
      "close_checkpoint",
      "Call after open_checkpoint with its exact continuation token.",
      schema: -> { string :token, "Exact continuation token", required: true }
    ) do |args|
      run.closed_with << args["token"]
      "CHECKPOINT_CLOSED=#{args["token"] == run.token}\n#{padding}"
    end
    [open_checkpoint, close_checkpoint]
  end

  def assert_survived(run)
    assert_predicate run.result, :completed?
    assert_equal 1, run.opened.length, "open_checkpoint did not execute exactly once"
    assert_equal [run.token], run.closed_with, "close_checkpoint did not receive the exact token"
    assert_equal 2, run.compactions.length, "the run did not cross two compaction boundaries"
    assert_equal(2, run.events.count { |event| event.type == :compaction })
    assert Integration.carried?(run.result.text, run.secret),
           "the final answer lost the secret: #{run.result.text.inspect}"
    stored = run.session.entries.filter_map { |entry| entry["message"] }
                .find { |message| message["tool_name"] == "open_checkpoint" }

    assert_includes Mistri::Message.from_h(stored).text, run.secret
    refute(run.replay_before_answer.any? do |message|
      message.tool? && message.tool_name == "open_checkpoint"
    end, "the compacted replay still contains the original checkpoint result")
  end
end
