require "../database"

module Burl
  module MCP
    # Notices, without waiting for a tool call, that the served notebook
    # was replaced on disk, so its final save runs (plan 285, A1b;
    # burl-fb's ruling on burl-ff's pass, 2026-10-17).
    #
    # `Database#replaced?` is what empties the WAL into the original
    # before the replacement's first opener can read it as its own, and
    # in burl-mcp nothing else asks it except a tool call. A server idle
    # between an agent's turns would otherwise hold its unsaved frames in
    # `<path>-wal` until the next call. So a fiber asks once an interval
    # until the replacement is seen and the final save is decided, then
    # stops.
    #
    # It runs only while the server's fiber waits on stdin: one scheduler
    # (`Burl::Runtime`), so it never interleaves with a tool call, and the
    # final save's idle check holds.
    class ReplacementWatch
      INTERVAL = 1.second

      def initialize(@db : Database, @interval : Time::Span = INTERVAL, @log : IO = STDERR)
      end

      def start : Nil
        spawn(name: "burl-mcp replacement watch") do
          until tick
            sleep @interval
          end
        end
      end

      # One look. True once the replacement is seen and the final save
      # is decided, which ends the watch.
      def tick : Bool
        return false unless @db.replaced?(save: true)
        return false unless outcome = @db.final_save
        @log.puts "burl-mcp: #{@db.path} was replaced on disk by another file; every write " \
                  "is refused until this server is restarted (final save: #{outcome})"
        true
      rescue ex
        @log.puts "burl-mcp: replacement watch: #{ex.message}"
        false
      end
    end
  end
end
