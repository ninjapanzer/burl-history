# Area 06 (formal-spec/06-autonumber.md): `autonumber`.

module PlantUML
  # `autonumber`, in each of its forms.
  class Autonumber < Element
    enum Action
      Start
      Stop
      Resume
    end

    getter action : Action
    getter start : Int32?
    getter increment : Int32?
    # `autonumber "<b>[000]"` -- kept verbatim, unparsed.
    getter format : String?

    def initialize(@line_number, @source, @action, @start = nil,
                   @increment = nil, @format = nil)
    end
  end

  # :nodoc:
  class Parser
    private def autonumber(rest, raw, number)
      case rest.downcase
      when "stop"
        @elements << Autonumber.new(number, raw, Autonumber::Action::Stop)
      when "resume"
        @elements << Autonumber.new(number, raw, Autonumber::Action::Resume)
      else
        format = nil
        if m = /"([^"]*)"/.match(rest)
          format = m[1]
          rest = rest.sub(m[0], "")
        end
        numbers = rest.scan(/\d+/).map(&.[0].to_i)
        @elements << Autonumber.new(number, raw, Autonumber::Action::Start,
          start: numbers[0]?, increment: numbers[1]?, format: format)
      end
    end
  end
end
