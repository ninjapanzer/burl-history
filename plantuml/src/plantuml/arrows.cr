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
  # Every field describes the arrow **as written**: `left_head` is the
  # glyph at the written left end, whichever participant sends. Which
  # one sends is `direction` (and `Message#sender`).
  #
  # ```
  # PlantUML::Arrow.parse("-->").not_nil!.style         # => PlantUML::LineStyle::Dotted
  # PlantUML::Arrow.parse("->").not_nil!.style          # => PlantUML::LineStyle::Solid
  # PlantUML::Arrow.parse("<-").not_nil!.direction      # => PlantUML::Direction::RightToLeft
  # PlantUML::Arrow.parse("-[#red]>").not_nil!.color    # => "#red"
  # PlantUML::Arrow.parse("->o").not_nil!.right_head    # => PlantUML::Head::Open
  # PlantUML::Arrow.parse("->o").not_nil!.right_circle? # => true
  # PlantUML::Arrow.parse("-o")                         # => nil
  # ```
  struct Arrow
    getter raw : String
    getter style : LineStyle
    getter left_head : Head
    getter right_head : Head
    getter direction : Direction
    # The `[...]` decoration, verbatim and without its brackets:
    # `-[#red]->` gives `"#red"`, `-[bold]->` gives `"bold"`. Its
    # `dashed`/`dotted` are already in `style` and its `hidden` in
    # `hidden?`; what else it says (a colour) is cosmetic.
    getter color : String?
    # A circle (`o`) at the written left / right end. It is drawn beside
    # the head, not instead of it (S3).
    getter? left_circle : Bool
    getter? right_circle : Bool
    # `-[hidden]>`: the message keeps its row and draws nothing (S2, T48).
    getter? hidden : Bool
    # The pixels `(N)` slants the line by, both ends added (S3, T58,
    # T158). Read, and not acted on: burl draws level arrows.
    getter inclination : Int32

    def initialize(@raw, @style, @left_head, @right_head, @direction, @color,
                   @left_circle = false, @right_circle = false,
                   @hidden = false, @inclination = 0)
    end

    # The left and right ends of an arrow, before and after the dashes,
    # loosely. **Not the grammar** (that is `DRESSING1`, `BODY`,
    # `DRESSING2`): this finds something arrow-shaped inside a line, and
    # `Parser::HYPHENATED` uses it to recognise a hyphenated name.
    LEFT_HEAD  = /[xo*]?(?:<{1,2}|\\{1,2}|\/{1,2})|[xo*]/
    RIGHT_HEAD = /(?:>{1,2}|\\{1,2}|\/{1,2})[xo*]?|[xo*]/

    # Something arrow-shaped, anchored nowhere.
    PATTERN = /(?:#{LEFT_HEAD})?-+(?:\[[^\]]*\])?-*(?:#{RIGHT_HEAD})?/

    # G0's `%s`: a blank, and the no-break space the Java adds to `\s`.
    # Written out because Crystal's `\s` is Unicode-aware and Java's is
    # not.
    WS = %q([ \t\f\x0B\x{00A0}])

    # G3: what may sit inside `-[...]->`, comma-separated.
    STYLE_TOKEN = %q((?:#[A-Za-z0-9_]+|dotted|dashed|plain|bold|hidden|norank|single|node|thickness=[0-9]+))
    STYLE       = "#{STYLE_TOKEN}(?:,#{STYLE_TOKEN})*"

    # G2, `CommandArrow.java:110-127`. The `x`/`o` of a terminator
    # carries its whitespace with it: one blank before it on the left,
    # one after it on the right.
    DRESSING1 = "(?:#{WS}[ox]|(?:#{WS}[ox]|\\([0-9]+\\))?<<?_?|(?:#{WS}[ox])?//?|(?:#{WS}[ox])?\\\\\\\\?)"
    DRESSING2 = "(?:_?>>?(?:[ox]#{WS}|\\([0-9]+\\))?|//?(?:[ox]#{WS})?|\\\\\\\\?(?:[ox]#{WS})?|[ox]#{WS})"

    # At least one dash, on either side of the one bracket.
    BODY = "(?:(?<ba1>-+)(?:\\[(?<bs1>#{STYLE})\\])?(?<bb1>-*)|(?<ba2>-*)(?:\\[(?<bs2>#{STYLE})\\])?(?<bb2>-+))"

    # A lexeme on its own: the blank a terminator needs is supplied by
    # the ends of the string.
    ALONE = Regex.new("\\A(?<d1>#{DRESSING1})?#{BODY}(?<d2>#{DRESSING2})?\\z", Regex::Options::IGNORE_CASE)

    # Parse a lexeme on its own, returning `nil` if it is not an arrow
    # the sequence grammar accepts.
    def self.parse(raw : String) : Arrow?
      m = ALONE.match(" #{raw} ".sub(/\A (?![ox])/i, "").sub(/(?<![ox]) \z/i, ""))
      return nil unless m
      result = from_match(raw, m)
      result.is_a?(Arrow) ? result : nil
    end

    # An arrow from a match of `DRESSING1`, `BODY` and `DRESSING2` named
    # `d1`, `ba*`/`bs*`/`bb*` and `d2`, or the reason the oracle refuses
    # it.
    def self.from_match(raw : String, m : Regex::MatchData) : Arrow | String
      dashes = (m["ba1"]? || m["ba2"]? || "").size + (m["bb1"]? || m["bb2"]? || "").size
      build(raw, m["d1"]? || "", m["d2"]? || "", dashes, m["bs1"]? || m["bs2"]?)
    end

    # `CommandArrow.executeArg` (`CommandArrow.java:300-420`), read in
    # terms of the arrow's written ends rather than its sender and
    # receiver -- the two agree end for end, which is what lets burl keep
    # `from`/`to` as written (D13).
    private def self.build(raw, dressing1, dressing2, dashes, style) : Arrow | String
      # `getDressing`: `_` removed, lower-cased (the patterns are
      # case-insensitive, so `X` is a cross too -- T41).
      d1 = dressing1.delete('_').downcase
      d2 = dressing2.delete('_').downcase
      pointing1 = d1.matches?(/[<\\\/]/)
      pointing2 = d2.matches?(/[>\\\/]/)
      x1 = d1.includes?('x')
      x2 = d2.includes?('x')

      # G4. An `o` alone does not say which way the arrow points.
      reversed = if pointing2 || (x1 && x2)
                   false
                 elsif pointing1
                   true
                 elsif x1 || x2
                   false
                 else
                   return "Illegal sequence arrow: it has no head, half head or x"
                 end
      both = pointing1 && pointing2

      # The receiver starts with a filled head; the sender has one only
      # when both ends point.
      left = Java::Normal if reversed || both
      right = Java::Normal if !reversed || both
      left = Java::Async if left && async?(d1)
      right = Java::Async if right && async?(d2)

      # A half applies to one head only: the receiver's.
      part = nil
      part = :top if d2.includes?('\\') || d1.includes?('/')
      part = :bottom if d2.includes?('/') || d1.includes?('\\')

      left = Java::Cross if x1
      right = Java::Cross if x2

      body_style, hidden = style_of(style, dashes)
      return body_style if body_style.is_a?(String)

      Arrow.new(
        raw: raw,
        style: body_style,
        left_head: head(left, reversed ? part : nil, d1.includes?('o')),
        right_head: head(right, reversed ? nil : part, d2.includes?('o')),
        direction: both ? Direction::Bidirectional : (reversed ? Direction::RightToLeft : Direction::LeftToRight),
        color: style,
        left_circle: d1.includes?('o'),
        right_circle: d2.includes?('o'),
        hidden: hidden,
        inclination: inclination(dressing1) + inclination(dressing2),
      )
    end

    # `ArrowHead`, the Java head kinds (`skin/ArrowHead.java:38-40`).
    private enum Java
      Normal
      Async
      Cross
    end

    # `>>`, `<<`, `\\` and `//` are async (`CommandArrow.java:340-348`).
    private def self.async?(d : String) : Bool
      d.includes?("<<") || d.includes?(">>") || d.includes?("\\\\") || d.includes?("//")
    end

    private def self.head(kind : Java?, part : Symbol?, circle : Bool) : Head
      case kind
      in Nil         then circle ? Head::Circle : Head::None
      in Java::Cross then Head::Cross
      in Java::Normal
        case part
        when :top    then Head::HalfTop
        when :bottom then Head::HalfBottom
        else              Head::Open
        end
      in Java::Async
        case part
        when :top    then Head::ThinHalfTop
        when :bottom then Head::ThinHalfBottom
        else              Head::Thin
        end
      end
    end

    # `getInclination`: the digits of an `(N)` dressing.
    private def self.inclination(dressing : String) : Int32
      dressing[/\(([0-9]+)\)/, 1]?.try(&.to_i) || 0
    end

    # The line style, from the dash count and the bracket (S2):
    # **dotted is more than one dash, counted across the bracket**, and
    # `dashed`/`dotted` make it dotted whatever the count
    # (`CommandArrow.java:351, 493-513`). Every token that is not one of
    # the four keywords `applyStyle` reads is looked up as a colour, and
    # the keywords that are not colours fail the line (G3, T50, T51).
    private def self.style_of(style : String?, dashes : Int32) : {LineStyle | String, Bool}
      line = dashes > 1 ? LineStyle::Dotted : LineStyle::Solid
      hidden = false
      (style || "").split(',', remove_empty: true).each do |token|
        case token.downcase
        when "dashed", "dotted" then line = LineStyle::Dotted
        when "bold"             then nil
        when "hidden"           then hidden = true
        else
          unless token.starts_with?('#')
            return {"`#{token}` is not a colour, and the oracle stops reading the diagram as a sequence diagram", false}
          end
        end
      end
      {line, hidden}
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
