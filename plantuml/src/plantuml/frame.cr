# Area 01 (formal-spec/01-lexical-and-frame.md): headings and the
# multi-line skip. The frame loop and comment stripping are inside
# `Parser#parse`, in parser.cr.

module PlantUML
  # :nodoc:
  class Parser
    private def heading(key, rest, raw, number, lines, index) : Int32
      if key == "legend"
        unsupported(number, raw, "legend", Unsupported::Reason::NotImplemented)
        return skip_to_end(lines, index, /\Aend\s*legend\z/i)
      end

      if rest.empty?
        body = [] of String
        terminator = /\Aend\s*#{key}\z/i
        while index < lines.size
          line = lines[index]
          index += 1
          break if terminator.match(line.strip)
          body << line.strip
        end
        rest = body.join("\n")
      end

      case key
      when "title"   then @title = rest
      when "header"  then @header = rest
      when "footer"  then @footer = rest
      when "caption" then @caption = rest
      end
      index
    end

    private def skip_to_end(lines, index, terminator) : Int32
      while index < lines.size
        line = lines[index]
        index += 1
        break if terminator.match(line.strip)
      end
      index
    end
  end
end
