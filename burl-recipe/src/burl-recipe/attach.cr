module BurlRecipe
  # The table or text block under a step whose line ends in `:` (ADR-0064,
  # section 3). Both sit indented deeper than the step. A Data Table is
  # consecutive `|` rows; a text block runs from one `"""` line to the
  # next, whatever is between them.
  module Attach
    QUOTES = %(""")

    # What sits under the step at `i`, and the index of the first line
    # after it.
    def self.read(reader : Parser::Reader, i : Int32, indent : Int32) : {Attached?, Int32}
      j = next_line(reader, i + 1)
      if j && deeper?(reader.text(j), indent)
        stripped = reader.text(j).strip
        return table(reader, j, indent) if stripped.starts_with?('|')
        return text(reader, j) if stripped.starts_with?(QUOTES)
      end
      n = reader.number(i)
      reader.problem(n, 0, reader.text(i).size,
        "This line ends with :, so it takes a table or a \"\"\" text block indented under it, and there is none")
      {nil, i + 1}
    end

    private def self.next_line(reader : Parser::Reader, from : Int32) : Int32?
      (from...reader.size).find { |j| !reader.text(j).strip.empty? }
    end

    private def self.deeper?(raw : String, indent : Int32) : Bool
      raw.size - raw.lstrip.size > indent
    end

    # The first row names the fields. A later row with a different number
    # of cells is marked, and kept as written.
    private def self.table(reader : Parser::Reader, j : Int32, indent : Int32) : {DataTable, Int32}
      first = reader.number(j)
      rows = [] of Array(String)
      while j < reader.size && deeper?(reader.text(j), indent) && reader.text(j).strip.starts_with?('|')
        row = cells(reader.text(j).strip)
        if (fields = rows.first?) && row.size != fields.size
          reader.problem(reader.number(j), 0, reader.text(j).size,
            "This row has #{row.size} cells, and the table's first row names #{fields.size} fields")
        end
        rows << row
        j += 1
      end
      {DataTable.new(first, rows.first, rows[1..]), j}
    end

    private def self.cells(row : String) : Array(String)
      inner = row.lchop('|')
      inner = inner.rchop('|') if inner.ends_with?('|')
      inner.split('|').map(&.strip)
    end

    # The text between the quote lines, with the opening line's indentation
    # taken off each line, as Gherkin does. A block the note ends inside is
    # marked at its opening line, and holds everything after it.
    private def self.text(reader : Parser::Reader, j : Int32) : {DocString, Int32}
      open = reader.text(j)
      margin = open.size - open.lstrip.size
      format = open.strip.lchop(QUOTES).strip.presence
      body = [] of String
      k = j + 1
      while k < reader.size && reader.text(k).strip != QUOTES
        line = reader.text(k)
        body << (line[0, margin].blank? ? line[{margin, line.size}.min..] : line.lstrip)
        k += 1
      end
      if k >= reader.size
        reader.problem(reader.number(j), margin, open.size, "This text block opens with \"\"\" and never closes")
      end
      {DocString.new(reader.number(j), format, body.join('\n')), {k + 1, reader.size}.min}
    end
  end
end
