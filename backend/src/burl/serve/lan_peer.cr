require "socket"
require "../discovery/interfaces"

module Burl
  module Serve
    # Who may connect to a burl served on `::` over IPv6: only this
    # network (Paul, REVIEW 2230 item 3, plan 411 slice D4). Most home
    # routers hand out global IPv6 addresses, so a socket on every address
    # is reachable from the internet wherever the router's firewall lets
    # it through, which IPv4 behind NAT never was. A peer is on this
    # network when its address is
    #
    # - loopback (`::1`), or IPv4 arriving mapped (`::ffff:0:0/96`), which
    #   is no wider than the `0.0.0.0` bind burl had before D4;
    # - link-local (`fe80::/10`) or unique-local (`fc00::/7`), which no
    #   router forwards onto the internet;
    # - inside one of this computer's own IPv6 prefixes, re-read at most
    #   once a second (`PREFIXES_FOR`), so a network joined while serving
    #   counts at once.
    #
    # Everyone else is turned away by `TimedServer` (`#admit?`).
    module LanPeer
      alias Prefix = {Bytes, Int32}

      # How long a read of this computer's prefixes is reused.
      PREFIXES_FOR = 1.second

      @@prefixes = [] of Prefix
      @@read_at : Time::Instant? = nil

      # Why `peer` may connect, or nil when it is outside this network.
      # `prefixes` are this computer's own, as `own_prefixes` reads them.
      def self.reason(peer : Socket::IPAddress, prefixes : Array(Prefix)) : String?
        addr = peer.@addr
        return "ipv4" unless addr.is_a?(LibC::In6Addr)
        # The raw bytes, not `peer.address` re-parsed: a link-local peer's
        # address carries its zone.
        six : LibC::In6Addr = addr
        bytes = Slice.new(pointerof(six).as(UInt8*), 16)
        return "loopback" if bytes[0, 15].all?(&.zero?) && bytes[15] == 1
        return "ipv4_mapped" if bytes[0, 10].all?(&.zero?) && bytes[10] == 0xff && bytes[11] == 0xff
        return "link_local" if bytes[0] == 0xfe && bytes[1] & 0xc0 == 0x80
        return "unique_local" if bytes[0] & 0xfe == 0xfc
        return "own_prefix" if prefixes.any? { |(network, length)| Discovery::Interface6.same_prefix?(bytes, network, length) } # rule:ownprefix
        nil
      end

      # This computer's IPv6 prefixes, every interface but loopback, the
      # link-local ones left out (`reason` takes all of `fe80::/10`).
      def self.own_prefixes : Array(Prefix)
        now = Time.instant
        read_at = @@read_at
        return @@prefixes if read_at && now - read_at < PREFIXES_FOR
        @@prefixes = Discovery::Interfaces.entries6.compact_map do |entry|
          next if entry.flags & Discovery::Interfaces::IFF_LOOPBACK != 0 || entry.address.link_local?
          {Discovery::Interface6.bytes(entry.address.address), entry.prefix}
        end
        @@read_at = now
        @@prefixes
      end
    end
  end
end
