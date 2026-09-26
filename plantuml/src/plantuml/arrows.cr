# Area 03 (formal-spec/03-arrows-and-messages.md): the arrow lexeme and
# messages.

module PlantUML
  # A parsed arrow lexeme -- the `->`, `-->>`, `-[#red]>` between two
  # participants.
  #
  # **A sequence arrow always contains at least one `-`.** That single
  # fact is why an unquoted participant name may not contain a hyphen,
  # and it is the load-bearing rule of this lexer; `CONFORMANCE.md`
  # records what the reference implementation does with `Foo-Bar -> Baz`
  # and it is not what anybody expects.
  #
  # ```
  # PlantUML::Arrow.parse("-->").not_nil!.style      # => PlantUML::LineStyle::Dotted
  # PlantUML::Arrow.parse("->").not_nil!.style       # => PlantUML::LineStyle::Solid
  # PlantUML::Arrow.parse("<-").not_nil!.direction   # => PlantUML::Direction::RightToLeft
  # PlantUML::Arrow.parse("-[#red]>").not_nil!.color # => "#red"
  # ```
  struct Arrow
    getter raw : String
    getter style : LineStyle
    getter left_head : Head
    getter right_head : Head
    getter direction : Direction
    # The `[...]` decoration, verbatim and without its brackets:
    # `-[#red]->` gives `"#red"`, `-[bold]->` gives `"bold"`.
    getter color : String?

    def initialize(@raw, @style, @left_head, @right_head, @direction, @color)
    end

    # The left and right ends of an arrow, before and after the dashes.
    #
    # An end can be two glyphs deep: `->x` is an arrowhead *and* a
    # terminating cross, and `x->` puts the cross on the source side
    # instead. That is why these are not a single character class.
    LEFT_HEAD  = /[xo*]?(?:<{1,2}|\\{1,2}|\/{1,2})|[xo*]/
    RIGHT_HEAD = /(?:>{1,2}|\\{1,2}|\/{1,2})[xo*]?|[xo*]/

    # The whole lexeme. Anchored nowhere, because `Message` uses it to
    # find the arrow inside a line.
    PATTERN = /(?:#{LEFT_HEAD})?-+(?:\[[^\]]*\])?-*(?:#{RIGHT_HEAD})?/

    ANCHORED = /\A#{PATTERN}\z/

    # Parse a lexeme on its own, returning `nil` if it is not an arrow.
    def self.parse(raw : String) : Arrow?
      return nil unless ANCHORED.match(raw)

      color = nil
      body = raw
      if m = /\[([^\]]*)\]/.match(raw)
        color = m[1]
        body = raw.sub(m[0], "")
      end

      dashes = body.count('-')
      return nil if dashes == 0

      lead = body[0, body.index('-') || 0]
      trail = body[(body.rindex('-') || 0) + 1..]

      Arrow.new(
        raw: raw,
        # **Dashes are counted across the bracket.** `-[bold]->` is two
        # dashes and therefore dotted, which is what the reference
        # implementation draws and is not obvious from looking at it.
        style: dashes >= 2 ? LineStyle::Dotted : LineStyle::Solid,
        left_head: head_for(lead),
        right_head: head_for(trail),
        direction: direction_for(lead, trail),
        color: color,
      )
    end

    private def self.head_for(text : String) : Head
      # The terminator wins over the arrowhead: `->x` draws a cross
      # where the head would be, so reporting `Open` for it would send a
      # renderer to the wrong glyph.
      return Head::Cross if text.includes?('x')
      return Head::Circle if text.includes?('o')
      case text
      when ""           then Head::None
      when "<<", ">>"   then Head::Thin
      when "<", ">"     then Head::Open
      when "\\", "\\\\" then Head::HalfTop
      when "/", "//"    then Head::HalfBottom
      else                   Head::Open
      end
    end

    private def self.direction_for(lead : String, trail : String) : Direction
      # `x` and `o` decorate an end without pointing anywhere, so they
      # are deliberately absent from both tests.
      left = lead.matches?(/[<\\\/]/)
      right = trail.matches?(/[>\\\/]/)
      if left && right
        Direction::Bidirectional
      elsif left
        Direction::RightToLeft
      else
        Direction::LeftToRight
      end
    end
  end

  # A message between two columns.
  class Message < Element
    getter from : String
    getter to : String
    getter arrow : Arrow
    getter label : String?
    # `++` / `--` / `**` / `!!` written after the target.
    getter? activates : Bool
    getter? deactivates : Bool
    getter? creates : Bool
    getter? destroys : Bool

    def initialize(@line_number, @source, @from, @to, @arrow, @label,
                   @activates = false, @deactivates = false,
                   @creates = false, @destroys = false)
    end

    # True when both ends are the same column.
    def self_message? : Bool
      from == to
    end
  end

  # :nodoc:
  class Parser
    MESSAGE = /
      \A(?<left>#{ENDPOINT})[ \t]*
      (?<arrow>#{Arrow::PATTERN})[ \t]*
      (?<right>#{ENDPOINT})
      (?<act>(?:[ \t]*(?:\+\+|--|\*\*|!!)(?:[ \t]*\#[A-Za-z0-9]+)?)*)
      [ \t]*(?::(?<label>.*))?\z
    /x

    private def message(m : Regex::MatchData, raw, number)
      arrow = Arrow.parse(m["arrow"])
      unless arrow
        unsupported(number, raw, m["arrow"], Unsupported::Reason::OutOfScope,
          "not an arrow this grammar knows")
        return
      end

      from = unquote(m["left"])
      to = unquote(m["right"])
      touch(from, number)
      touch(to, number)

      act = m["act"]? || ""
      @elements << Message.new(
        number, raw, from, to, arrow,
        m["label"]?.try(&.strip).presence,
        activates: act.includes?("++"),
        deactivates: act.includes?("--"),
        creates: act.includes?("**"),
        destroys: act.includes?("!!"),
      )
    end
  end
end
