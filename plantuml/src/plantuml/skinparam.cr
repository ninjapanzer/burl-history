# Area 07 (formal-spec/07-skinparam-and-style.md): `skinparam`, one-line
# and block.

module PlantUML
  # `skinparam key value`, or one entry of a `skinparam name { ... }`
  # block flattened to the same shape.
  class Skinparam < Element
    getter key : String
    getter value : String
    # True for the subset that changes *layout* rather than only colour.
    # `Skinparam.layout?` is the list, and it is short on purpose.
    getter? layout : Bool

    def initialize(@line_number, @source, @key, @value, @layout)
    end

    # The skinparams that move something.
    #
    # Everything else is read and recorded and changes no geometry: burl
    # draws in its own theme, so a colour is information about the
    # source rather than an instruction. Compared case-insensitively,
    # because PlantUML does.
    LAYOUT = %w[
      sequencemessagealign
      maxmessagesize
      wrapwidth
      participantpadding
      boxpadding
      sequenceboxpadding
      responsemessagebelowarrow
      lifelinestrategy
      sequencereferencealign
      defaultfontsize
      defaultfontname
      padding
      style
      sequencearrowthickness
      sequenceparticipant
    ]

    # ```
    # PlantUML::Skinparam.layout?("maxMessageSize") # => true
    # PlantUML::Skinparam.layout?("ArrowColor")     # => false
    # ```
    def self.layout?(key : String) : Bool
      LAYOUT.includes?(key.downcase)
    end
  end

  # :nodoc:
  class Parser
    private def skinparam_block(prefix, raw, number, lines, index) : Int32
      while index < lines.size
        line = lines[index].strip
        index += 1
        break if line == "}"
        next if line.empty? || line.starts_with?("'")
        if m = /\A(\S+)\s+(.*)\z/.match(line)
          skinparam("#{prefix}#{m[1]}", m[2].strip, lines[index - 1], number + (index - 1))
        end
      end
      index
    end

    private def skinparam(key, value, raw, number)
      @skinparams[key] = value
      @elements << Skinparam.new(number, raw, key, value, Skinparam.layout?(key))
    end
  end
end
