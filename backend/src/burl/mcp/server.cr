require "./protocol"
require "./tools"
require "./idle_compactor"

module Burl
  module MCP
    # The one place that touches real pipes: read a line, hand it to
    # `Protocol`, write back whatever comes out.
    #
    # `@input`/`@output` are injectable so a spec can run a whole session
    # through an `IO::Memory` pair. That is not test scaffolding for its
    # own sake — the stdio contract has three rules that are only
    # observable at this layer (one message per line, nothing but messages
    # on stdout, exit on EOF), and a spec that could not see the bytes
    # could not check any of them.
    #
    # `@lock` is held around each request, and the idle compactor takes
    # the same one, so a request never runs inside a compaction (plan 247,
    # COMPACTMCP). A line read during one waits for it.
    #
    # ## Two ways to end, one way out
    #
    # EOF on stdin is the protocol's graceful shutdown: the client closes
    # the pipe and expects the process to leave promptly, escalating to
    # SIGTERM and then SIGKILL if it does not. `#stop` (which `src/mcp.cr`
    # wires to SIGTERM, plan 411 MCPTERM-SPANS) ends `#run` the same way,
    # so `mcp.cr`'s `ensure` flushes the exporter and closes the database
    # on either. The trap only signals: nothing is flushed or closed from
    # inside it. A request already under way finishes first (fibers do not
    # preempt one another, and a tool call does not yield mid-write), and
    # so does a compaction already holding the lock, which `#run` waits
    # out before returning. No new compaction starts after a stop. That is
    # the hazard `mcp.cr`'s EOF comment names: a kill inside `#compact!`'s
    # tail rewrite leaves the file without its lean tail, and a compaction
    # begun on the way out is the one most likely to meet the SIGKILL.
    class Server
      def initialize(@protocol : Protocol, @input : IO = STDIN, @output : IO = STDOUT,
                     @lock : Mutex = Mutex.new, @compactor : IdleCompactor? = nil)
        @stop = Channel(Nil).new(1)
      end

      # Asks `#run` to return at the next request boundary, as at EOF. Safe
      # to call from a signal trap, and more than once.
      def stop : Nil
        select
        when @stop.send(nil)
        else
        end
      end

      def run : Nil
        lines = Channel(String?).new
        spawn(name: "burl-mcp stdin") do
          @input.each_line { |line| lines.send(line) }
          lines.send(nil)
        rescue IO::Error
          lines.send(nil)
        end
        loop do
          line = select
          when received = lines.receive
            received
          when @stop.receive
            nil
          end
          break unless line
          @compactor.try(&.touch)
          response = @lock.synchronize { @protocol.handle_line(line) }
          next unless response

          # `puts` plus an explicit flush, per message. The client blocks
          # on a complete line, so a buffered response is a hung session
          # rather than a slow one — and Crystal buffers a pipe by
          # default, unlike a terminal.
          @output.puts response
          @output.flush
        end
        # No compaction starts from here on, and one already running is
        # waited out: it holds the lock for its whole length (rule:stopcompact).
        @compactor.try(&.stop)
        @lock.synchronize { }
      end
    end
  end
end
