# The `Parser` skeleton: its state, the line loop and the dispatch. Every
# area file reopens `Parser` with that area's private defs.

module PlantUML
  # :nodoc:
  class Parser
    def initialize(@source : String)
      @elements = [] of Element
      @participants = [] of Participant
      @skinparams = {} of String => String
      @name = nil.as(String?)
      @title = nil.as(String?)
      @header = nil.as(String?)
      @footer = nil.as(String?)
      @caption = nil.as(String?)
      @footbox = true
      @opened = false
      @closed = false
      @box = nil.as(String?)
    end

    def parse : Diagram
      lines = @source.lines
      index = 0
      in_block_comment = false
      seen_body = false

      while index < lines.size
        raw = lines[index]
        number = index + 1
        index += 1
        text = raw.strip

        if in_block_comment
          in_block_comment = false if text.includes?("'/")
          next
        end
        if text.starts_with?("/'")
          in_block_comment = true unless text.includes?("'/")
          next
        end
        next if text.empty?
        next if text.starts_with?("'")

        if m = /\A@start(\w+)(?:\s+(.*))?\z/.match(text)
          if m[1] == "uml"
            if @opened
              unsupported(number, raw, "a second @startuml in one source",
                Unsupported::Reason::OutOfScope)
            else
              @opened = true
              @name = m[2]?.try(&.strip).presence
            end
          else
            unsupported(number, raw, "@start#{m[1]}",
              Unsupported::Reason::OutOfScope,
              "only sequence diagrams are in scope")
          end
          next
        end

        if /\A@end\w*\z/.match(text)
          @closed = true
          next
        end

        seen_body = true
        index = dispatch(text, raw, number, lines, index)
      end

      # A body with no frame at all is complete; a frame that opened and
      # never closed is not.
      complete = @opened ? @closed : seen_body

      Diagram.new(
        name: @name, title: @title, header: @header, footer: @footer,
        caption: @caption, elements: @elements, participants: @participants,
        skinparams: @skinparams, footbox: @footbox, complete: complete,
      )
    end

    # Handle one body line. Returns the index to continue reading from,
    # which the multi-line forms advance past their own terminator.
    private def dispatch(text, raw, number, lines, index) : Int32
      case
      when text.starts_with?('!')
        unsupported(number, raw, text.split(/\s/).first,
          Unsupported::Reason::OutOfScope, "the preprocessor is out of scope")
      when m = /\A(hide|show)\s+(.+)\z/i.match(text)
        if m[2].downcase == "footbox"
          @footbox = m[1].downcase == "show"
        else
          unsupported(number, raw, "#{m[1]} #{m[2]}", Unsupported::Reason::NotImplemented)
        end
      when text =~ /\Aend\s+box\z/i
        @box = nil
      when m = /\Abox\s*(.*)\z/i.match(text)
        rest = m[1]
        label = if q = /\A"([^"]*)"/.match(rest)
                  q[1]
                else
                  rest.split(/\s+#/).first.strip.presence
                end
        @box = label
      when m = /\A(title|header|footer|caption|legend)\b(.*)\z/i.match(text)
        return heading(m[1].downcase, m[2].strip, raw, number, lines, index)
      when m = /\A(?:autonumber)\b(.*)\z/i.match(text)
        autonumber(m[1].strip, raw, number)
      when m = /\Askinparam\s+(\S+)\s*\{\z/i.match(text)
        return skinparam_block(m[1], raw, number, lines, index)
      when m = /\Askinparam\s+(\S+)\s+(.*)\z/i.match(text)
        skinparam(m[1], m[2].strip, raw, number)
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
      when m = /\A(activate|deactivate|destroy|create)\s+(.+)\z/i.match(text)
        lifeline(m[1].downcase, m[2].strip, raw, number)
      when m = /\Areturn\b(.*)\z/i.match(text)
        @elements << Return.new(number, raw, m[1].strip.presence)
      when text =~ /\Aend(\s+(alt|opt|loop|par|par2|break|critical|group|ref))?\z/i
        @elements << GroupEnd.new(number, raw)
      when m = /\Aelse\b(.*)\z/i.match(text)
        @elements << GroupElse.new(number, raw, m[1].strip.presence)
      when m = /\Aand\b(.*)\z/i.match(text)
        # Not a keyword here, whatever a Mermaid habit suggests. The
        # reference implementation rejects the whole diagram; so does
        # this, by name.
        unsupported(number, raw, "and", Unsupported::Reason::OutOfScope,
          "`par` branches are separated by `else`; `and` is a syntax error")
      when m = /\A(#{GROUP_KEYWORDS.keys.join("|")})\b(.*)\z/i.match(text)
        group(m[1].downcase, m[2].strip, raw, number)
      when m = /\A(h|r)?note\b(.*)\z/i.match(text)
        return note(m[1]?, m[2].strip, raw, number, lines, index)
      when m = /\Aref\b(.*)\z/i.match(text)
        return reference(m[1].strip, raw, number, lines, index)
      when m = /\A(#{PARTICIPANT_KEYWORDS.keys.join("|")})\s+(.+)\z/i.match(text)
        participant_decl(m[1].downcase, m[2].strip, raw, number)
      when m = MESSAGE.match(text)
        message(m, raw, number)
      when HYPHENATED.match(text)
        unsupported(number, raw, text.split(/\s+/).first,
          Unsupported::Reason::OutOfScope,
          "an unquoted participant name may not contain a hyphen -- " \
          "quote it, and the reference implementation stops treating " \
          "the whole diagram as a sequence diagram if you do not")
      else
        unsupported(number, raw, text.split(/\s+/).first,
          Unsupported::Reason::OutOfScope,
          "not a line of the sequence grammar")
      end
      index
    end
  end
end
