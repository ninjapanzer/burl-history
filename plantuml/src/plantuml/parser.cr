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
      @box = nil.as(Box?)
    end

    def parse : Diagram
      # The frame loop, comments and line joining: frame.cr (area 01).
      complete = read_frame(@source.lines)
      autonumber_refuse_unstarted_resumes
      refuse_activation_errors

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
        preprocessor(number, raw, text)
      when m = /\A(hide|show)\s+(.+)\z/i.match(text)
        if m[2].downcase == "footbox"
          @footbox = m[1].downcase == "show"
        else
          unsupported(number, raw, "#{m[1]} #{m[2]}", Unsupported::Reason::NotImplemented)
        end
      when box_command(text, raw, number)
      when after = frame_line(text, raw, number, lines, index)
        return after
      when autonumber_line?(text)
        autonumber(text, raw, number)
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
      when LIFELINE_LINE.matches?(text)
        lifeline_line(text, raw, number)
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
      when next_index = declaration(text, raw, number, lines, index)
        return next_index
      when m = MESSAGE.match(text)
        message(m, raw, number)
      when hyphenated(text, raw, number)
      else
        unsupported(number, raw, text.split(/\s+/).first,
          Unsupported::Reason::OutOfScope,
          "not a line of the sequence grammar")
      end
      index
    end
  end
end
