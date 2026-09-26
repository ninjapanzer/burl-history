# Area 05 (formal-spec/05-groups-notes-dividers.md): groups, notes,
# `ref`, dividers and spacers.

module PlantUML
  # A `note`, `hnote` or `rnote`, in either its one-line or its
  # `end note` form.
  class Note < Element
    getter position : NotePosition
    getter shape : NoteShape
    getter participants : Array(String)
    getter text : String
    getter color : String?

    def initialize(@line_number, @source, @position, @shape,
                   @participants, @text, @color = nil)
    end
  end

  # `alt` / `opt` / `loop` / `par` / `break` / `critical` / `group`.
  class GroupStart < Element
    getter kind : GroupKind
    getter label : String?
    # `group A [B]` -- the bracketed second label PlantUML draws on the
    # right of the frame.
    getter secondary_label : String?

    def initialize(@line_number, @source, @kind, @label, @secondary_label = nil)
    end
  end

  # `else`, which separates the branches of every multi-branch group.
  #
  # **Including `par`.** `and` is not a keyword in this grammar; see
  # `CONFORMANCE.md`.
  class GroupElse < Element
    getter label : String?

    def initialize(@line_number, @source, @label)
    end
  end

  # `end`, closing the innermost open group.
  class GroupEnd < Element
  end

  # `== text ==`.
  class Divider < Element
    getter text : String

    def initialize(@line_number, @source, @text)
    end
  end

  # `...`, `...text...`, `|||` and `||42||` -- the two ways a diagram
  # asks for vertical space.
  class Spacer < Element
    enum Kind
      # `...` or `...five minutes later...`
      Delay
      # `|||` or `||42||`
      Gap
    end

    getter kind : Kind
    getter text : String?
    getter pixels : Int32?

    def initialize(@line_number, @source, @kind, @text = nil, @pixels = nil)
    end
  end

  # :nodoc:
  class Parser
    GROUP_KEYWORDS = {
      "alt"      => GroupKind::Alt,
      "opt"      => GroupKind::Opt,
      "loop"     => GroupKind::Loop,
      "par"      => GroupKind::Par,
      "par2"     => GroupKind::Par2,
      "break"    => GroupKind::Break,
      "critical" => GroupKind::Critical,
      "group"    => GroupKind::Group,
    }

    private def group(word, rest, raw, number)
      kind = GROUP_KEYWORDS[word]
      secondary = nil
      if m = /\[([^\]]*)\]\z/.match(rest)
        secondary = m[1]
        rest = rest[0...m.begin(0)].strip
      end
      @elements << GroupStart.new(number, raw, kind, rest.presence, secondary)
    end

    NOTE_HEAD = /
      \A(?<pos>over|left\s+of|right\s+of|left|right)
      (?<targets>[^:\#]*)
      (?:\s*(?<color>\#[A-Za-z0-9]+))?
      \s*(?::(?<text>.*))?\z
    /xi

    private def note(prefix, rest, raw, number, lines, index) : Int32
      shape = case prefix
              when "h" then NoteShape::Hexagon
              when "r" then NoteShape::Rectangle
              else          NoteShape::Folded
              end

      m = NOTE_HEAD.match(rest)
      unless m
        unsupported(number, raw, "note", Unsupported::Reason::NotImplemented,
          "unrecognised note placement")
        return index
      end

      position = case m["pos"].downcase.gsub(/\s+/, " ")
                 when "over"     then NotePosition::Over
                 when "left of"  then NotePosition::LeftOf
                 when "right of" then NotePosition::RightOf
                 when "left"     then NotePosition::Left
                 else                 NotePosition::Right
                 end

      targets = m["targets"].split(',').map { |t| unquote(t.strip) }.reject(&.empty?)
      targets.each { |t| touch(t, number) }

      text = m["text"]?.try(&.strip)
      if text.nil? || text.empty?
        body = [] of String
        while index < lines.size
          line = lines[index]
          index += 1
          break if /\Aend\s*[hr]?note\z/i.match(line.strip)
          body << line.strip
        end
        text = body.join("\n")
      end

      @elements << Note.new(number, raw, position, shape, targets, text, m["color"]?)
      index
    end

    # `name | "quoted name"` (`Pattern2.java:56,59`): a Unicode letter or
    # digit, `_`, `.` or `@`, or anything between quotes.
    QNAME = %q{(?:[\p{L}\p{N}_.@]+|["\x{201C}\x{201D}][^"\x{201C}\x{201D}]+["\x{201C}\x{201D}])}
    # `ColorParser.java:43`: at least two word characters.
    COLOUR = %q{\#\w+[-\\|/]?\w+}
    URL    = %q{\[\[[^\]]*\]\]}

    REF_OVER  = /\Aref(?:#{COLOUR})?\s+over\s+#{QNAME}(?:\s*,\s*#{QNAME})*\s*(?:#{URL})?\s*/i
    REF_LINE  = /#{REF_OVER}:(?<text>.*)\z/i
    REF_BLOCK = /#{REF_OVER}(?:\#\w+)?\z/i
    # `"end" [ws] ["ref"]`: a bare `end` closes a ref too (G12, T34).
    REF_END = /\Aend(?:\s?ref)?\z/i

    # `ref`, refused whole in all three shapes (D11). The multi-line
    # form consumes its body and its closer, so a bare `end` inside it
    # never reaches grouping. One with no closer is refused on its
    # opening line, where the oracle rejects it (T38), and the lines
    # after it are read as usual.
    private def reference(text, raw, number, lines, index) : Int32
      if REF_LINE.match(text)
        unsupported(number, raw, "ref", Unsupported::Reason::NotImplemented,
          "a reference frame points at a diagram burl has no way to resolve")
        return index
      end
      unless REF_BLOCK.match(text)
        unsupported(number, raw, "ref", Unsupported::Reason::OutOfScope,
          "`ref` needs `over` and a participant; the reference implementation rejects this line")
        return index
      end
      if closer = block_closer(lines, index, REF_END)
        unsupported(number, raw, "ref", Unsupported::Reason::NotImplemented,
          "a reference frame points at a diagram burl has no way to resolve")
        closer + 1
      else
        unsupported(number, raw, "ref", Unsupported::Reason::OutOfScope,
          "a multi-line `ref` with no `end ref`; the reference implementation rejects it")
        index
      end
    end

    # The index of the first line from `index` on that `terminator`
    # matches once stripped, or nil when no line does.
    private def block_closer(lines, index, terminator) : Int32?
      (index...lines.size).find { |i| terminator.match(lines[i].strip) }
    end
  end
end
