require "socket"
require "./on_link"

module Burl
  module Discovery
    # One interface the mDNS group is joined and announced on: its name,
    # its IPv4 address, and the subnet that address is on.
    record Interface, name : String, address : String, subnet : OnLink::Subnet do
      # An interface for a spec: `address` on a /24.
      def self.at(address : String, name : String = "spec0") : Interface
        ip = OnLink.parse(address) || raise ArgumentError.new("#{address.inspect} is not an IPv4 address")
        new(name, address, OnLink::Subnet.new(ip, 0xFFFFFF00_u32))
      end

      def includes?(address : String) : Bool
        ip = OnLink.parse(address)
        !ip.nil? && subnet.includes?(ip)
      end
    end

    # One interface `ff02::fb` is joined on (plan 411 slice D4): its index,
    # which IPv6 joins and sends by; the address announced on it; its
    # link-local address, which its multicast leaves from; and its wider
    # prefixes, for telling an asker on the link from one beyond it.
    record Interface6, name : String, index : Int32, address : String, link_local : String?,
      prefixes : Array({Bytes, Int32}) = [] of {Bytes, Int32} do
      # An interface for a spec: `address` on a /64.
      def self.at(address : String, name : String = "spec0", index : Int32 = 1) : Interface6
        link = address.downcase.starts_with?("fe80") ? address : nil
        new(name, index, address, link, link ? [] of {Bytes, Int32} : [{bytes(address), 64}])
      end

      # Whether an asker's address is on this interface: any link-local
      # address heard on it, or an address inside one of its prefixes.
      def on_link?(from : Socket::IPAddress) : Bool
        return from.zone_id == index if from.link_local?
        mine = Interface6.bytes(from.address)
        prefixes.any? { |(network, length)| Interface6.same_prefix?(mine, network, length) }
      end

      def self.bytes(address : String) : Bytes
        addr = Socket::IPAddress.new(address, 0).@addr
        raise ArgumentError.new("#{address} is not IPv6") unless addr.is_a?(LibC::In6Addr)
        # A variable of the struct's own type: `pointerof` on the union
        # would point at its type tag, not the address.
        six : LibC::In6Addr = addr
        Slice.new(pointerof(six).as(UInt8*), 16).dup
      end

      def self.same_prefix?(a : Bytes, b : Bytes, length : Int32) : Bool
        full, rest = length.divmod(8)
        return false unless a[0, full] == b[0, full]
        return true if rest == 0 || full >= 16
        mask = (0xFF_u8 << (8 - rest)) & 0xFF_u8
        (a[full] & mask) == (b[full] & mask)
      end
    end

    # Which interfaces discovery uses (plan 411 slice D3).
    #
    # Joining the group with no interface named lets the routing table
    # pick one, and it picks the interface the default route uses. On a
    # computer on two networks that leaves one of them out, and on a
    # full-tunnel VPN it is the tunnel, so a served burl drops off its own
    # LAN (measured 2026-12-05, netns arms 10 and 10b). So discovery joins
    # and announces on every interface that can carry the group itself.
    module Interfaces
      IFF_LOOPBACK  = 0x8_u32
      IFF_MULTICAST = {% if flag?(:darwin) %} 0x8000_u32 {% else %} 0x1000_u32 {% end %}

      # One IPv4 entry from getifaddrs, before the rule below is applied.
      record Entry, name : String, flags : UInt32, address : UInt32, mask : UInt32?

      # An interface left out, and why, for the span that reports the choice.
      record Skipped, name : String, reason : String

      # `joined6` is the IPv6 half (plan 411 slice D4): an interface with
      # no IPv4 address can be in it, which is why it is a list of its own.
      record Choice, joined : Array(Interface), skipped : Array(Skipped),
        joined6 : Array(Interface6) = [] of Interface6

      # One IPv6 entry from getifaddrs.
      record Entry6, name : String, flags : UInt32, address : Socket::IPAddress, prefix : Int32

      # The interfaces to use, and those left out, from this host's
      # getifaddrs.
      def self.current : Choice
        v4 = choose(entries)
        Choice.new(v4.joined, v4.skipped, choose6(entries6))
      end

      # The IPv6 rule: the same flags as IPv4's, and one address announced
      # per interface, a unique-local or global one before link-local,
      # because a link-local address is reachable only through the
      # interface it is on.
      def self.choose6(entries : Array(Entry6), index : Proc(String, Int32) = ->(name : String) { LibC.if_nametoindex(name).to_i }) : Array(Interface6)
        entries.group_by(&.name).compact_map do |name, mine|
          next if refusal(mine.first)
          link = mine.find(&.address.link_local?)
          wide = mine.reject(&.address.link_local?)
          chosen = wide.first? || link
          next unless chosen
          number = index.call(name)
          next unless number > 0
          prefixes = wide.map { |e| {Interface6.bytes(e.address.address), e.prefix} }
          Interface6.new(name, number, chosen.address.address, link.try(&.address.address), prefixes)
        end
      end

      # This host's IPv6 entries, in getifaddrs' order.
      def self.entries6 : Array(Entry6)
        result = [] of Entry6
        return result unless LibIfaddrs.getifaddrs(out head) == 0
        begin
          entry = head
          while entry
            ifa = entry.value
            address = ifa.ifa_addr
            if !address.null? && address.value.sa_family == LibC::AF_INET6
              ip = Socket::IPAddress.from(address, sizeof(LibC::SockaddrIn6))
              prefix = ifa.ifa_netmask.null? ? 128 : prefix_length(ifa.ifa_netmask)
              result << Entry6.new(String.new(ifa.ifa_name), ifa.ifa_flags, ip, prefix)
            end
            entry = ifa.ifa_next
          end
        ensure
          LibIfaddrs.freeifaddrs(head)
        end
        result
      end

      # Bits set in an IPv6 netmask. On darwin a mask can arrive trimmed
      # (see `OnLink.ipv4_from`); missing bytes are zero.
      private def self.prefix_length(mask : LibC::Sockaddr*) : Int32
        length = {% if flag?(:darwin) %} mask.value.sa_len.to_i {% else %} sizeof(LibC::SockaddrIn6) {% end %}
        bytes = Slice.new(mask.as(UInt8*), sizeof(LibC::SockaddrIn6))
        (8...24).sum(0) { |i| i < length ? bytes[i].popcount.to_i : 0 }
      end

      # The rule. An interface is used when it is up, carries multicast,
      # and is neither loopback nor point-to-point; its first IPv4 address
      # is the one announced on it. A point-to-point interface is a tunnel
      # (WireGuard, OpenVPN's tun, a macOS utun), and mDNS is not meant to
      # cross one: `OnLink` already refuses askers on one, ruled
      # 2026-10-17.
      def self.choose(entries : Array(Entry)) : Choice
        joined = [] of Interface
        skipped = [] of Skipped
        entries.each do |entry|
          next if joined.any? { |i| i.name == entry.name } || skipped.any? { |s| s.name == entry.name }
          if reason = refusal(entry)
            skipped << Skipped.new(entry.name, reason)
          elsif subnet = OnLink.subnet_for(entry.flags, entry.address, entry.mask)
            joined << Interface.new(entry.name, OnLink.dotted(entry.address), subnet)
          else
            skipped << Skipped.new(entry.name, "netmask wider than /8")
          end
        end
        Choice.new(joined, skipped)
      end

      private def self.refusal(entry : Entry | Entry6) : String?
        flags = entry.flags
        return "down" if flags & OnLink::IFF_UP == 0
        return "loopback" if flags & IFF_LOOPBACK != 0
        return "point-to-point" if flags & OnLink::IFF_POINTOPOINT != 0
        return "no multicast" if flags & IFF_MULTICAST == 0
        nil
      end

      # This host's IPv4 entries, in getifaddrs' order.
      def self.entries : Array(Entry)
        result = [] of Entry
        return result unless LibIfaddrs.getifaddrs(out head) == 0
        begin
          entry = head
          while entry
            ifa = entry.value
            address = ifa.ifa_addr
            if !address.null? && address.value.sa_family == LibC::AF_INET
              if ip = OnLink.ipv4_of(address)
                mask = ifa.ifa_netmask.null? ? nil : OnLink.ipv4_of(ifa.ifa_netmask)
                result << Entry.new(String.new(ifa.ifa_name), ifa.ifa_flags, ip, mask)
              end
            end
            entry = ifa.ifa_next
          end
        ensure
          LibIfaddrs.freeifaddrs(head)
        end
        result
      end

      # Joins or leaves the group on one interface, named by its address.
      # `UDPSocket#join_group` always passes INADDR_ANY, and `setsockopt`
      # is protected on `Socket`, so this sets `ip_mreq` itself.
      def self.membership(socket : UDPSocket, group : String, interface : Interface, join : Bool) : Nil
        request = LibC::IpMreq.new
        request.imr_multiaddr = in_addr(group)
        request.imr_interface = in_addr(interface.address)
        option = join ? LibC::IP_ADD_MEMBERSHIP : LibC::IP_DROP_MEMBERSHIP
        if LibC.setsockopt(socket.fd, LibC::IPPROTO_IP, option, pointerof(request).as(Void*), sizeof(LibC::IpMreq)) != 0
          raise Socket::Error.from_errno("#{join ? "joining" : "leaving"} #{group} on #{interface.name}")
        end
      end

      # Joins or leaves `ff02::fb` on one interface, named by its index.
      def self.membership6(socket : UDPSocket, group : String, interface : Interface6, join : Bool) : Nil
        request = LibC::Ipv6Mreq.new
        addr = Socket::IPAddress.new(group, 0).@addr
        raise Socket::Error.new("#{group} is not IPv6") unless addr.is_a?(LibC::In6Addr)
        request.ipv6mr_multiaddr = addr
        request.ipv6mr_interface = interface.index.to_u32
        option = join ? LibC::IPV6_JOIN_GROUP : LibC::IPV6_LEAVE_GROUP
        if LibC.setsockopt(socket.fd, LibC::IPPROTO_IPV6, option, pointerof(request).as(Void*), sizeof(LibC::Ipv6Mreq)) != 0
          raise Socket::Error.from_errno("#{join ? "joining" : "leaving"} #{group} on #{interface.name}")
        end
      end

      private def self.in_addr(address : String) : LibC::InAddr
        addr = Socket::IPAddress.new(address, 0).@addr
        raise Socket::Error.new("#{address} is not IPv4") unless addr.is_a?(LibC::InAddr)
        addr
      end

      # Called with each choice made: who made it ("serve" or "list"),
      # the choice, and the address the routing table would have sent
      # from. Nil here, so this tree still builds with no shards
      # (`discovery_spec.cr`); `serve/discovery_trace.cr` sets it to
      # report a span.
      class_property reporter : Proc(String, Choice, String?, Nil)? = nil

      def self.report(who : String, choice : Choice, routed : String?) : Nil
        reporter.try &.call(who, choice, routed)
      end
    end
  end
end
