# frozen_string_literal: true

require "delegate"

module CompactionEval
  # How a compaction's summary is made. "provider": an agent compacts, and the
  # provider writes the summary where it has a compaction of its own. "own":
  # an agent compacts with the gem's own summary. "text": the compactor runs
  # outside an agent and asks with the text alone.
  module Summaries
    KINDS = %w[provider own text].freeze
    AGENT_SYSTEM = "You are an assistant working with tools on the task in this conversation."

    # Keeps what a summarizer was shown, so the judge audits the summary
    # against the transcript it was written from and nothing else.
    class Recording < SimpleDelegator
      def transcripts = (@transcripts ||= [])

      def stream(messages:, system: nil, **options, &)
        shown = transcript_of(messages, system, options)
        transcripts << shown if shown
        __getobj__.stream(messages: messages, system: system, **options, &)
      end

      private

      # The conversation a summary request held: inside the text, before
      # the summary prompt, or the whole request of a provider's compaction.
      def transcript_of(messages, system, options)
        if system == Mistri::Compactor::SUMMARIZER_SYSTEM
          messages.last.text[%r{<conversation>.*</conversation>}m].to_s
        elsif options[:compaction]
          conversation(messages)
        elsif closing?(messages.last)
          conversation(messages[0...-1])
        end
      end

      def closing?(message)
        asked = message.text.to_s
        [Mistri::Compactor::CLOSING_CHECKPOINT_PROMPT,
         Mistri::Compactor::CLOSING_UPDATE_PROMPT].any? { |prompt| asked.start_with?(prompt) }
      end

      def conversation(messages)
        text = Mistri::Compactor::Text.of(messages, Float::INFINITY)
        "<conversation>\n#{text}\n</conversation>"
      end
    end

    module_function

    def kind(name)
      return name if KINDS.include?(name)

      raise ArgumentError, "summary must be one of #{KINDS.join(", ")}"
    end

    # An agent's compaction repeats the conversation, so its request names
    # the tools the session called.
    def make(kind, session, summarizer, settings)
      if kind == "text"
        return Mistri::Compactor.call(session: session, provider: summarizer, settings: settings)
      end

      tools = session.messages.flat_map(&:tool_calls).map(&:name).uniq.map do |name|
        Mistri::Tool.define(name, "Runs #{name}.") { "" }
      end
      Mistri::Agent.new(provider: summarizer, session: session, system: AGENT_SYSTEM,
                        tools: tools, compaction: settings).compact
    end
  end
end
