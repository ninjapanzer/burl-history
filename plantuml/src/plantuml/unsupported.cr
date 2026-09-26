# Area 09 (formal-spec/09-errors-and-refusal.md): the element that keeps
# the subset honest.

module PlantUML
  # A line the sequence grammar does not accept, or accepts and this
  # shard does not implement.
  #
  # **This is the element that keeps the subset honest.** A renderer is
  # expected to refuse a diagram that holds one of these, naming
  # `#construct`, rather than drawing the rest and hoping.
  #
  # The distinction between the two reasons is not academic. A construct
  # PlantUML itself rejects is a *bug in the note*; one PlantUML accepts
  # and this shard does not is a *gap in burl*, and only the second is a
  # promise to the reader.
  class Unsupported < Element
    enum Reason
      # In PlantUML's sequence grammar, not implemented here.
      NotImplemented
      # Not in the sequence grammar at all: the preprocessor, another
      # diagram type, or a line the reference implementation rejects.
      OutOfScope
    end

    getter construct : String
    getter reason : Reason
    getter detail : String?

    def initialize(@line_number, @source, @construct, @reason, @detail = nil)
    end

    def message : String
      base = "burl does not draw this yet: #{construct}"
      detail ? "#{base} (#{detail})" : base
    end
  end

  # :nodoc:
  class Parser
    private def unsupported(number, raw, construct, reason, detail = nil)
      @elements << Unsupported.new(number, raw, construct, reason, detail)
    end
  end
end
