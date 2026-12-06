require "http/server"

module Burl
  module Serve
    # An `HTTP::Server` whose every accepted socket carries a read timeout
    # (READTIMEOUT, plan 247; the break pass on 34d819f14, F1). Without
    # one, any caller, a stranger included, could hold a connection and
    # its fiber open for good by stalling its request line, its headers or
    # its body, on every route (the pairing request's body comes before any
    # credential at all).
    #
    # The limit is per read, never a total: each read waits at most
    # `read_timeout` for any bytes, so an upload that keeps moving, however
    # slowly, never meets it, and neither does a long answer, since a host
    # writing a response is not reading. It also closes a kept-alive
    # connection that sits idle between requests that long.
    class TimedServer < HTTP::Server
      getter read_timeout : Time::Span

      def initialize(@read_timeout : Time::Span, handler : HTTP::Handler::HandlerProc)
        super(handler)
      end

      protected def dispatch(io)
        io.read_timeout = @read_timeout if io.is_a?(Socket) # rule:readtimeout
        super
      end

      # Every address, IPv4 and IPv6, on one socket: `::` with
      # `IPV6_V6ONLY` cleared, so IPv4 clients arrive as mapped addresses
      # whatever the system's default (`net.ipv6.bindv6only`). A host with
      # IPv6 switched off gets `0.0.0.0`, as before plan 411 slice D4.
      def bind_lan(port : Int32) : Socket::IPAddress
        socket = TCPServer.new(Socket::Family::INET6)
        begin
          socket.reuse_address = true
          socket.ipv6_only = false
          socket.bind("::", port)
          socket.listen
        rescue ex : Socket::Error
          socket.close
          return bind_tcp("0.0.0.0", port)
        end
        bind(socket)
        socket.local_address
      end
    end
  end
end
