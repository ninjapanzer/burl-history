require "http/server"
require "../trace"
require "./lan_peer"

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
    #
    # Bound with `#bind_lan`, it also turns away every peer from outside
    # this network (`LanPeer`, plan 411 slice D4): the connection is
    # closed before a byte is read, counted, reported as a span, and
    # logged at most once every `LOG_EVERY`, since a scanner on the
    # internet can knock all day. A bind to a named address is the
    # person's own choice of who may reach it and is never checked.
    class TimedServer < HTTP::Server
      LOG_EVERY = 60.seconds

      getter read_timeout : Time::Span
      # Where a turned-away connection is said; nil says nothing.
      property log : IO? = nil
      # This computer's own IPv6 prefixes; a spec injects its own.
      property prefixes : Proc(Array(LanPeer::Prefix)) = -> { LanPeer.own_prefixes }
      # How many connections `#bind_lan`'s check has turned away.
      getter turned_away = Atomic(Int64).new(0)

      @lan_only = false
      @logged_at : Time::Instant? = nil

      def initialize(@read_timeout : Time::Span, handler : HTTP::Handler::HandlerProc, @log : IO? = nil)
        super(handler)
      end

      # Whether `peer` may connect: anyone, unless this server was bound
      # with `#bind_lan`; then only this network.
      def admit?(peer : Socket::IPAddress) : Bool
        return true unless @lan_only # rule:wildcardonly
        !LanPeer.reason(peer, @prefixes.call).nil?
      end

      protected def dispatch(io)
        if io.is_a?(TCPSocket) && (peer = (io.remote_address rescue nil)) && !admit?(peer)
          turn_away(io, peer)
          return
        end
        io.read_timeout = @read_timeout if io.is_a?(Socket) # rule:readtimeout
        super
      end

      # Closes without a word: an answer would tell a stranger a burl is
      # here. The span carries the count, never the address (ADR-0044 §3);
      # the log, which stays on this computer, names it.
      private def turn_away(io : IO, peer : Socket::IPAddress) : Nil
        io.close rescue nil
        count = @turned_away.add(1) + 1
        Trace.tracer.span("burl.serve.turned_away", Burl::OTel::Attributes{
          "burl.serve.peer_verdict"      => "outside_network",
          "burl.serve.turned_away_count" => count,
        }) { }
        now = Time.instant
        logged = @logged_at
        return if logged && now - logged < LOG_EVERY
        @logged_at = now
        @log.try do |sink|
          sink.puts("burl-serve: turned away #{peer.address}, outside this network (#{count} so far)")
          sink.flush
        end
      end

      # Every address, IPv4 and IPv6, on one socket: `::` with
      # `IPV6_V6ONLY` cleared, so IPv4 clients arrive as mapped addresses
      # whatever the system's default (`net.ipv6.bindv6only`). A host with
      # IPv6 switched off gets `0.0.0.0`, as before plan 411 slice D4.
      # Either way, only this network may connect (`#admit?`).
      def bind_lan(port : Int32) : Socket::IPAddress
        @lan_only = true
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
