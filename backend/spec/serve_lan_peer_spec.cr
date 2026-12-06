require "./spec_helper"
require "../src/burl/serve/timed_server"

# Who may connect to a burl served on `::` (plan 411 slice D4; Paul,
# REVIEW 2230 item 3: only this network). The netns arm 11c turns a real
# peer away; these pin each class of address and the wildcard-only rule.

private def lan_peer_at(address : String) : Socket::IPAddress
  Socket::IPAddress.new(address, 40000)
end

private def lan_peer_prefix(address : String, length : Int32) : Burl::Serve::LanPeer::Prefix
  {Burl::Discovery::Interface6.bytes(address), length}
end

private def lan_peer_server(prefixes : Array(Burl::Serve::LanPeer::Prefix)) : Burl::Serve::TimedServer
  server = Burl::Serve::TimedServer.new(1.second, ->(context : HTTP::Server::Context) { context.response.print("here"); nil })
  server.prefixes = -> { prefixes }
  server
end

describe Burl::Serve::LanPeer do
  own = [lan_peer_prefix("2001:db8:96::", 64)]

  it "lets in IPv4, loopback, mapped IPv4, link-local and unique-local whatever the prefixes" do
    Burl::Serve::LanPeer.reason(lan_peer_at("203.0.113.7"), own).should eq("ipv4")
    Burl::Serve::LanPeer.reason(lan_peer_at("::1"), own).should eq("loopback")
    Burl::Serve::LanPeer.reason(lan_peer_at("::ffff:203.0.113.7"), own).should eq("ipv4_mapped")
    Burl::Serve::LanPeer.reason(lan_peer_at("fe80::1"), own).should eq("link_local")
    Burl::Serve::LanPeer.reason(lan_peer_at("febf::1"), own).should eq("link_local")
    Burl::Serve::LanPeer.reason(lan_peer_at("fd97::2"), own).should eq("unique_local")
    Burl::Serve::LanPeer.reason(lan_peer_at("fc00::2"), own).should eq("unique_local")
  end

  it "lets in a global address inside one of this computer's prefixes" do
    Burl::Serve::LanPeer.reason(lan_peer_at("2001:db8:96::9"), own).should eq("own_prefix")
    Burl::Serve::LanPeer.reason(lan_peer_at("2001:db8:96:0:ffff::1"), own).should eq("own_prefix")
  end

  it "turns away a global address outside every prefix, even one bit outside" do
    Burl::Serve::LanPeer.reason(lan_peer_at("2001:db8:97::1"), own).should be_nil
    Burl::Serve::LanPeer.reason(lan_peer_at("2001:db8:96:1::1"), own).should be_nil
    Burl::Serve::LanPeer.reason(lan_peer_at("2001:db8:96::9"), [] of Burl::Serve::LanPeer::Prefix).should be_nil
    # Neither link-local nor unique-local: one bit past each range.
    Burl::Serve::LanPeer.reason(lan_peer_at("fec0::1"), own).should be_nil
    Burl::Serve::LanPeer.reason(lan_peer_at("fe00::1"), own).should be_nil
  end
end

describe Burl::Serve::TimedServer do
  it "checks peers only when bound to every address with bind_lan" do
    named = lan_peer_server([] of Burl::Serve::LanPeer::Prefix)
    named.bind_tcp("127.0.0.1", 0)
    named.admit?(lan_peer_at("2001:db8:97::1")).should be_true

    wild = lan_peer_server([lan_peer_prefix("2001:db8:96::", 64)])
    wild.bind_lan(0)
    wild.admit?(lan_peer_at("2001:db8:97::1")).should be_false
    wild.admit?(lan_peer_at("2001:db8:96::5")).should be_true
    wild.admit?(lan_peer_at("192.168.1.20")).should be_true
  ensure
    named.try(&.close)
    wild.try(&.close)
  end

  it "reads the injected prefixes on every connection, so a network joined while serving counts" do
    prefixes = [] of Burl::Serve::LanPeer::Prefix
    server = lan_peer_server(prefixes)
    server.bind_lan(0)
    server.admit?(lan_peer_at("2001:db8:96::5")).should be_false
    prefixes << lan_peer_prefix("2001:db8:96::", 64)
    server.admit?(lan_peer_at("2001:db8:96::5")).should be_true
  ensure
    server.try(&.close)
  end

  it "still answers a peer on this network once bound with bind_lan" do
    server = lan_peer_server([] of Burl::Serve::LanPeer::Prefix)
    address = server.bind_lan(0)
    spawn { server.listen }
    Fiber.yield
    host = address.family.inet6? ? "[::1]" : "127.0.0.1"
    HTTP::Client.get("http://#{host}:#{address.port}/").body.should eq("here")
    server.turned_away.get.should eq(0)
  ensure
    server.try(&.close)
  end
end

# Reaches `#turn_away`, which `#dispatch` calls for a peer `#admit?`
# refuses; a spec cannot connect from outside this network (arm 11c can).
private class LanPeerKnocker < Burl::Serve::TimedServer
  def knock(io : IO, peer : Socket::IPAddress) : Nil
    turn_away(io, peer)
  end
end

describe "a connection turned away" do
  it "is closed, counted, reported as a span without its address, and logged once a minute" do
    log = IO::Memory.new
    server = LanPeerKnocker.new(1.second, ->(context : HTTP::Server::Context) { nil })
    server.log = log
    spans = [] of Burl::OTel::Span
    first = IO::Memory.new
    Burl::Trace.with_tracer(Burl::OTel::Tracer.new(->(span : Burl::OTel::Span) { spans << span; nil })) do
      server.knock(first, lan_peer_at("2001:db8:97::1"))
      server.knock(IO::Memory.new, lan_peer_at("2001:db8:97::2"))
    end
    first.closed?.should be_true
    server.turned_away.get.should eq(2)
    turned = spans.select { |span| span.name == "burl.serve.turned_away" }
    turned.map(&.attributes["burl.serve.turned_away_count"]).should eq([1_i64, 2_i64])
    turned.all? { |span| span.attributes["burl.serve.peer_verdict"] == "outside_network" }.should be_true
    turned.each do |span|
      span.attributes.each { |_, value| value.to_s.should_not contain("2001:db8") }
    end
    log.to_s.lines.should eq(["burl-serve: turned away 2001:db8:97::1, outside this network (1 so far)"])
  end
end
