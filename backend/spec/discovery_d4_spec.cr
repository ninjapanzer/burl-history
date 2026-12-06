require "./spec_helper"
require "../src/burl/serve"

# Plan 411 slice D4: IPv6. The parts that need no network: which IPv6
# address an interface announces, the AAAA record on the wire, which
# address a row shows, and the URL it fills. The wire half is arm 11 of
# `spec/discovery/netns-serve.sh`.

private alias D4Interfaces = Burl::Discovery::Interfaces

private def d4_entry(name : String, address : String, prefix : Int32 = 64,
                     flags : UInt32 = Burl::Discovery::OnLink::IFF_UP | D4Interfaces::IFF_MULTICAST)
  D4Interfaces::Entry6.new(name, flags, Socket::IPAddress.new(address, 0), prefix)
end

private def d4_advert(*addresses : String) : Burl::Discovery::Advert
  Burl::Discovery::Advert.serving("notes", "nixos", "SHA256:ab12" + "A" * 39, 7373_u16, "192.168.1.40").at(*addresses)
end

private def d4_round_trip(advert : Burl::Discovery::Advert) : Burl::Discovery::Advert
  answers, additionals = advert.records
  bytes = Burl::Discovery::Message.encode(Burl::Discovery::Message.response(answers, additionals))
  Burl::Discovery::Advert.from_packet?(Burl::Discovery::Message.decode(bytes)) || raise "no advert"
end

describe "Burl::Discovery::Interfaces.choose6" do
  it "announces a unique-local or global address before link-local, and link-local when it is all there is" do
    index = ->(name : String) { name == "eth0" ? 2 : name == "eth1" ? 3 : 0 }
    chosen = D4Interfaces.choose6([
      d4_entry("eth0", "fe80::1"),
      d4_entry("eth0", "fd97::2"),
      d4_entry("eth1", "fe80::3"),
      d4_entry("lo", "::1", 128, Burl::Discovery::OnLink::IFF_UP | D4Interfaces::IFF_LOOPBACK),
      d4_entry("gone0", "fd97::9"),
    ], index)
    chosen.map { |i| "#{i.name} #{i.index} #{i.address} #{i.link_local}" }.should eq([
      "eth0 2 fd97::2 fe80::1", "eth1 3 fe80::3 fe80::3",
    ])
  end

  it "counts an asker as on the link by its prefix, or by the interface a link-local one was heard on" do
    eth0 = Burl::Discovery::Interface6.at("fd97::2", "eth0", 2)
    eth0.on_link?(Socket::IPAddress.new("fd97::77", 5353)).should be_true
    eth0.on_link?(Socket::IPAddress.new("fd98::77", 5353)).should be_false
    eth0.on_link?(Socket::IPAddress.v6(0xfe80, 0, 0, 0, 0, 0, 0, 7, port: 5353, zone_id: 2)).should be_true
    eth0.on_link?(Socket::IPAddress.v6(0xfe80, 0, 0, 0, 0, 0, 0, 7, port: 5353, zone_id: 3)).should be_false
  end
end

describe "an IPv6 address on the wire and in a row" do
  it "carries an AAAA record and reads it back in its short form" do
    d4_round_trip(d4_advert("fd97::2")).addresses.should eq(["fd97::2"])
  end

  it "leaves a link-local address's zone off the wire" do
    d4_round_trip(d4_advert("fe80::1%eth0")).addresses.should eq(["fe80::1"])
  end

  it "lists a host heard both ways at its IPv4 address, as the frame draws it" do
    d4_round_trip(d4_advert("fd97::2", "192.168.1.40")).addresses.should eq(["192.168.1.40", "fd97::2"])
  end

  it "puts an IPv6 address in brackets in the URL a row fills, zone and all" do
    d4_advert("fd97::2").base_url.should eq("http://[fd97::2]:7373")
    d4_advert("fe80::1%eth0").base_url.should eq("http://[fe80::1%eth0]:7373")
    d4_advert("192.168.1.40").base_url.should eq("http://192.168.1.40:7373")
  end
end

describe "a LAN serve" do
  it "binds :: and still answers over IPv4" do
    with_test_db do |db|
      host = Burl::Serve::Host.new(db, Burl::Serve::Gate.new, log: nil,
        interfaces: -> { D4Interfaces::Choice.new([] of Burl::Discovery::Interface, [] of D4Interfaces::Skipped) })
      bound = host.bind("::", 0)
      spawn { host.listen }
      begin
        # `::`, or `0.0.0.0` where IPv6 is switched off; IPv4 answers either way.
        ["::", "0.0.0.0"].should contain(bound.address)
        response = HTTP::Client.get("http://127.0.0.1:#{bound.port}/host")
        response.status_code.should_not eq(0)
      ensure
        host.close
      end
    end
  end
end
