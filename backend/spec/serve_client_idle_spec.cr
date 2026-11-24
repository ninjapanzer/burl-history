require "./spec_helper"
require "../src/burl/serve"

# `Serve::Client` gives up on a host that goes silent (plan 412 backlog,
# "The check has a read timeout"). A host that accepts the connection and
# never answers used to hold the caller for good. The limit is per read,
# so a host that keeps sending, however slowly, still completes.

# Runs the block in a fiber and gives up on it after `within`, so a client
# that hangs fails the example instead of hanging the suite.
private def idle_watchdog(within : Time::Span, work : -> T) : T? forall T
  done = Channel(T).new(1)
  spawn { done.send(work.call) }
  select
  when value = done.receive
    value
  when timeout(within)
    nil
  end
end

private def with_idle_limit(limit : Time::Span, &)
  saved = Burl::Serve::Client.idle_timeout
  Burl::Serve::Client.idle_timeout = limit
  begin
    yield
  ensure
    Burl::Serve::Client.idle_timeout = saved
  end
end

ROOTS_JSON = %({"live":"abc","roots":[{"name":"main","hash":"h1","kind":"live","created_at":"2026-11-24T00:00:00Z"}]})

describe "Burl::Serve::Client idle limit" do
  it "returns the no-answer refusal from a host that accepts and never answers" do
    server = TCPServer.new("127.0.0.1", 0)
    held = [] of TCPSocket
    spawn do
      while client = server.accept?
        held << client
      end
    end
    begin
      with_idle_limit(300.milliseconds) do
        url = "http://127.0.0.1:#{server.local_address.port}"
        outcome = idle_watchdog(5.seconds, -> do
          begin
            Burl::Serve::Client.roots(url, "code")
            "answered"
          rescue ex : Burl::Serve::Client::Unreachable
            "unreachable"
          rescue ex
            ex.class.name
          end
        end)
        outcome.should eq("unreachable")
      end
    ensure
      server.close
      held.each(&.close)
    end
  end

  it "waits on a host that keeps sending, even when the whole answer takes longer than the limit" do
    server = TCPServer.new("127.0.0.1", 0)
    spawn do
      while client = server.accept?
        spawn do
          # Drain the request head, then answer one byte per 100 ms: 15x the
          # 300 ms limit in total, never silent for as long as the limit.
          while (line = client.gets) && !line.strip.empty?
          end
          client << "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: #{ROOTS_JSON.bytesize}\r\n\r\n"
          client.flush
          ROOTS_JSON.each_byte do |byte|
            client.write_byte(byte)
            client.flush
            sleep 100.milliseconds
          end
          client.close
        end
      end
    end
    begin
      with_idle_limit(300.milliseconds) do
        url = "http://127.0.0.1:#{server.local_address.port}"
        started = Time.instant
        answer = idle_watchdog(20.seconds, -> { Burl::Serve::Client.roots(url, "code").live })
        answer.should eq("abc")
        (Time.instant - started).should be > 300.milliseconds
      end
    ensure
      server.close
    end
  end
end
