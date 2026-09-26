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
    # The text between `<<` and `>>`, read and not acted on. It styles
    # the note; it is never part of a participant's name (T57).
    getter stereotype : String?
    # A leading `/` or `&`: drawn on the previous note's row (T56).
    getter? merged : Bool

    def initialize(@line_number, @source, @position, @shape,
                   @participants, @text, @color = nil, @stereotype = nil,
                   @merged = false)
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

    # Dispatch's one call for a group line, a note or a ref. Returns the
    # index to continue reading from, or nil when the line is none of
    # them.
    private def group_or_note(text, raw, number, lines, index) : Int32?
      case
      when text =~ /\Aend(\s+(alt|opt|loop|par|par2|break|critical|group|ref))?\z/i
        @elements << GroupEnd.new(number, raw)
      when m = /\Aelse\b(.*)\z/i.match(text)
        @elements << GroupElse.new(number, raw, m[1].strip.presence)
      when m = /\A(#{GROUP_KEYWORDS.keys.join("|")})\b(.*)\z/i.match(text)
        group(m[1].downcase, m[2].strip, raw, number)
      when /\A(?:&\s*)?(?:\/\s*)?[hr]?note\b/i.match(text)
        return note(text, raw, number, lines, index)
      when /\Aref\b/i.match(text)
        return reference(text, raw, number, lines, index)
      else
        return nil
      end
      index
    end

    # Dispatch's one call for a divider, a delay or a gap. True when the
    # line was one, and has been recorded.
    private def spacing(text, raw, number) : Bool
      case
      when m = /\A==+\s*(.*?)\s*==+\z/.match(text)
        @elements << Divider.new(number, raw, m[1])
      when m = /\A\.\.\.(.*?)\.\.\.\z/.match(text)
        @elements << Spacer.new(number, raw, Spacer::Kind::Delay, text: m[1].presence)
      when text == "..."
        @elements << Spacer.new(number, raw, Spacer::Kind::Delay)
      when m = /\A\|\|(\d*)\|\|\z/.match(text)
        @elements << Spacer.new(number, raw, Spacer::Kind::Gap, pixels: m[1].to_i?)
      when text == "|||"
        @elements << Spacer.new(number, raw, Spacer::Kind::Gap)
      else
        return false
      end
      true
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

    # The four note commands of `SequenceDiagramFactory.java:116-145`, in
    # the order they are tried there: a participant note, a note over two,
    # a note across, and an arrow note -- each first with its `: text`,
    # and then as a block. `NOTE_TAIL` is `stereo [colour] ws* [url] ws*`.
    NOTE_PREFIX = %q{\A(?:(?<amp>&)\s*)?(?<slash>/)?\s*}
    NOTE_STYLE  = %q{(?<style>[hr]?note)\s*(?:<<(?<stereo1>.*?)>>)?\s*}
    NOTE_TAIL   = %q{\s*(?:<<(?<stereo2>.*?)>>)?\s*(?<color>} + COLOUR + %q{)?\s*(?<url>} + URL + %q{)?\s*}

    # `of` takes any amount of whitespace here, where the oracle's
    # one-line form takes exactly one character of it (D16, T52: two
    # spaces there reclassify the whole diagram as a class diagram).
    # Undecided -- open question 4 of the spec -- so burl stays lenient.
    NOTE_ON     = /#{NOTE_PREFIX}#{NOTE_STYLE}(?<pos>right|left|over)\s+(?:of\s+)?(?<p1>#{QNAME})#{NOTE_TAIL}/i
    NOTE_OVER2  = /#{NOTE_PREFIX}#{NOTE_STYLE}(?<pos>over)\s+(?<p1>#{QNAME})\s*,\s*(?<p2>#{QNAME})#{NOTE_TAIL}/i
    NOTE_ACROSS = /\A(?<slash>\/)?\s*#{NOTE_STYLE}(?<pos>across|accross)#{NOTE_TAIL}/i
    NOTE_ARROW  = /\A#{NOTE_STYLE}(?<pos>right|left|bottom|top)#{NOTE_TAIL}/i

    NOTE_FORMS  = [NOTE_ON, NOTE_OVER2, NOTE_ACROSS, NOTE_ARROW]
    NOTE_LINES  = NOTE_FORMS.map { |r| Regex.new("#{r.source}:(?<text>.*)\\z", r.options) }
    NOTE_BLOCKS = NOTE_FORMS.map { |r| Regex.new("#{r.source}\\z", r.options) }

    # Any closer closes any participant note, with at most one whitespace
    # character after `end` (G19, T53, T98); an arrow note's block closes
    # only on `end note` (`FactorySequenceNoteOnArrowCommand.java:185`).
    NOTE_END       = /\Aend\s?[hr]?note\z/i
    ARROW_NOTE_END = /\Aend\s?note\z/i

    private def note(text, raw, number, lines, index) : Int32
      block = false
      m = NOTE_LINES.each.compact_map(&.match(text)).first?
      unless m
        m = NOTE_BLOCKS.each.compact_map(&.match(text)).first?
        block = true
      end
      style = /\A[&\/\s]*([hr]?note)/i.match(text).try(&.[1].downcase) || "note"
      unless m
        unsupported(number, raw, style, Unsupported::Reason::OutOfScope,
          "not a note the sequence grammar accepts; the reference implementation rejects this line")
        return index
      end

      pos = m["pos"].downcase
      if pos == "accross"
        unsupported(number, raw, style, Unsupported::Reason::OutOfScope,
          "Use 'across' instead of 'accross' -- the reference implementation's own message")
        return index
      end
      if m["url"]?
        unsupported(number, raw, style, Unsupported::Reason::NotImplemented,
          "a link on a note")
        return index
      end

      targets = [m["p1"]?, m["p2"]?].compact.map { |t| unquote(t) }
      position = case pos
                 when "across" then NotePosition::Across
                 when "top"    then NotePosition::Top
                 when "bottom" then NotePosition::Bottom
                 when "over"   then NotePosition::Over
                 when "left"   then targets.empty? ? NotePosition::Left : NotePosition::LeftOf
                 else               targets.empty? ? NotePosition::Right : NotePosition::RightOf
                 end

      if block
        arrow = position.left? || position.right? || position.top? || position.bottom?
        closer = block_closer(lines, index, arrow ? ARROW_NOTE_END : NOTE_END)
        unless closer
          unsupported(number, raw, style, Unsupported::Reason::OutOfScope,
            "a multi-line note with no `end note`; the reference implementation rejects it")
          return index
        end
        body = shared_indent_removed(lines[index...closer])
        index = closer + 1
      else
        body = m["text"].strip
      end

      targets.each { |t| touch(t, number) }
      shape = case style
              when "hnote" then NoteShape::Hexagon
              when "rnote" then NoteShape::Rectangle
              else              NoteShape::Folded
              end
      @elements << Note.new(number, raw, position, shape, targets, body,
        m["color"]?, m["stereo1"]? || m["stereo2"]?, !!(m["amp"]? || m["slash"]?))
      index
    end

    # A block's lines, with only the indentation they all share removed
    # (`removeEmptyColumns`, S28, T99). Blank lines are kept, empty, and
    # do not count towards the shared indentation.
    private def shared_indent_removed(body : Array(String)) : String
      body = body.map(&.rstrip)
      indent = body.reject(&.empty?).min_of? { |l| l.size - l.lstrip.size } || 0
      body.map { |l| l.empty? ? l : l[indent..] }.join("\n")
    end
  end
end
