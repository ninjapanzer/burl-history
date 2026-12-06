module Burl
  module Discovery
    # The IPv6 half of the browser (plan 411 slice D4): a second socket,
    # joined to `ff02::fb` on every interface that has IPv6, asked on
    # alongside the IPv4 one. Kept apart from `browser.cr` so the IPv4
    # path reads as it did.
    #
    # With two sockets, one blocking read cannot serve both, so each gets
    # a fiber that hands what it reads to `@inbox`, and `#receive` waits on
    # that. With no IPv6 socket nothing changes: no fibers, no channel.
    class Browser
      @socket6 : UDPSocket? = nil
      @joined6 = [] of Interface6
      @inbox : Channel({Bytes, Socket::IPAddress})? = nil

      private def open6 : Nil
        joined = @interfaces.call.joined6
        return if joined.empty?
        socket = UDPSocket.new(Socket::Family::INET6)
        begin
          socket.reuse_address = true
          socket.reuse_port = true
          socket.ipv6_only = true
          socket.bind("::", @port)
          @joined6 = joined.select do |interface|
            Interfaces.membership6(socket, GROUP_V6, interface, join: true)
            true
          rescue ex : Socket::Error
            log("not joining #{GROUP_V6} on #{interface.name}: #{ex.message}")
            false
          end
          raise Socket::Error.new("could not join #{GROUP_V6} on any interface") if @joined6.empty?
          socket.multicast_hops = 1
          @socket6 = socket
        rescue ex : Socket::Error
          socket.close
          log("not listening over IPv6: #{ex.message}")
        end
      end

      # Starts one reader per socket, once both are open.
      private def start_inbox : Nil
        inbox = Channel({Bytes, Socket::IPAddress}).new(64)
        @inbox = inbox
        {@socket, @socket6}.each do |socket|
          next unless socket
          spawn do
            buffer = Bytes.new(Message::MAX_PACKET)
            loop do
              size, from = socket.receive(buffer)
              inbox.send({buffer[0, size].dup, from})
            rescue IO::Error | Channel::ClosedError
              break
            end
          end
        end
      end

      private def close6 : Nil
        @inbox.try &.close
        @inbox = nil
        if socket = @socket6
          @socket6 = nil
          socket.close
        end
      end

      # Once out of each IPv6 interface. Its copy loops back from the
      # interface's link-local address, which the kernel sends `ff02::`
      # from, so that is a source too.
      private def ask6(bytes : Bytes) : Array(String)
        socket = @socket6
        return [] of String unless socket
        @joined6.compact_map do |interface|
          socket.multicast_interface(interface.index.to_u32)
          socket.send(bytes, to: Socket::IPAddress.new(GROUP_V6, @port))
          [interface.link_local, interface.address]
        rescue ex : Socket::Error
          log("could not ask on #{interface.name}: #{ex.message}")
          nil
        end.flatten.compact
      end

      # The next datagram from either socket, or nil at the timeout.
      private def receive_inbox(inbox : Channel({Bytes, Socket::IPAddress}), timeout : Time::Span) : {Bytes, Socket::IPAddress}?
        select
        when got = inbox.receive?
          raise IO::Error.new("the browser is closed") unless got
          got
        when timeout(timeout)
          nil
        end
      end

      # A link-local address reaches its host only through the interface
      # it was heard on, so it takes that interface's name as its zone:
      # `fe80::1%eth0`, which is how the row shows it and `fetch` takes it.
      # One heard with no interface to name is dropped.
      private def zoned(advert : Advert, from : Socket::IPAddress) : Advert
        return advert unless advert.addresses.any?(&.downcase.starts_with?("fe80:"))
        zone = from.family.inet6? && from.zone_id > 0 ? Browser.interface_name(from.zone_id) : nil
        addresses = advert.addresses.compact_map do |address|
          next address unless address.downcase.starts_with?("fe80:")
          zone ? "#{address}%#{zone}" : nil
        end
        advert.with_addresses(addresses)
      end

      def self.interface_name(index : Int32) : String?
        buffer = Bytes.new(64)
        name = LibC.if_indextoname(index.to_u32, buffer.to_unsafe.as(LibC::Char*))
        name.null? ? nil : String.new(name)
      end
    end
  end
end
