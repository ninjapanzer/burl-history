# Area 04 (formal-spec/04-lifelines-and-activation.md): activation,
# destruction and `return`.

module PlantUML
  # `activate A`, `deactivate A`, `destroy A`.
  class Lifeline < Element
    enum Action
      Activate
      Deactivate
      Destroy
      Create
    end

    getter action : Action
    getter target : String
    getter color : String?

    def initialize(@line_number, @source, @action, @target, @color = nil)
    end
  end

  # `return`, the shorthand for a dotted reply that also deactivates.
  class Return < Element
    getter label : String?

    def initialize(@line_number, @source, @label)
    end
  end

  # :nodoc:
  class Parser
    private def lifeline(word, rest, raw, number)
      color = nil
      if m = /\s(\#\S+)\z/.match(rest)
        color = m[1]
        rest = rest[0...m.begin(0)]
      end
      action = case word
               when "activate"   then Lifeline::Action::Activate
               when "deactivate" then Lifeline::Action::Deactivate
               when "destroy"    then Lifeline::Action::Destroy
               else                   Lifeline::Action::Create
               end
      target = unquote(rest.strip)
      touch(target, number)
      @elements << Lifeline.new(number, raw, action, target, color)
    end
  end
end
