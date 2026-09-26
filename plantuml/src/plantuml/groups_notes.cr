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

    private def reference(rest, raw, number, lines, index) : Int32
      unsupported(number, raw, "ref", Unsupported::Reason::NotImplemented,
        "a reference frame points at a diagram burl has no way to resolve")
      rest.includes?(':') ? index : skip_to_end(lines, index, /\Aend\s*ref\z/i)
    end
  end
end
