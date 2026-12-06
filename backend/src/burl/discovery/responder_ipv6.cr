module Burl
  module Discovery
    # The IPv6 half of the responder (plan 411 slice D4): a second socket,
    # on `[::]:5353`, joined to `ff02::fb` on every interface that has
    # IPv6, announcing and answering there. It is kept apart from
    # `responder.cr` so the IPv4 path reads as it did.
    #
    # It runs only for a serve bound to `::`, the only one whose HTTP
    # socket an IPv6 address reaches; `Serve::Host` sets
    # `#interfaces6` for that bind and leaves it empty otherwise.
    class Responder
      # Where `ff02::fb` is joined and announced; set before `#open`.
      property interfaces6 : Array(Interface6) = [] of Interface6

      @socket6 : UDPSocket? = nil

      private def open6(port : Int32) : UDPSocket?
        socket = UDPSocket.new(Socket::Family::INET6)
        begin
          socket.reuse_address = true
          socket.reuse_port = true
          # IPv6 only: the IPv4 group has its own socket, and a dual-stack
          # socket would hear every IPv4 question twice.
          socket.ipv6_only = true
          socket.bind("::", port)
          joined = @interfaces6.select do |interface|
            Interfaces.membership6(socket, GROUP_V6, interface, join: true)
            true
          rescue ex : Socket::Error
            log("not joining #{GROUP_V6} on #{interface.name}: #{ex.message}")
            false
          end
          raise Socket::Error.new("could not join #{GROUP_V6} on any interface") if joined.empty?
          @interfaces6 = joined
          socket.multicast_hops = 1
          socket
        rescue ex : Socket::Error
          # IPv6 that will not open (switched off on this host) leaves the
          # IPv4 half as it was.
          socket.close
          log("not advertising over IPv6: #{ex.message}")
          @interfaces6 = [] of Interface6
          nil
        end
      end

      private def close6 : Nil
        if socket = @socket6
          socket.close
          @socket6 = nil
        end
      end

      # Once out of each interface, each carrying that interface's own
      # addresses: its IPv6 one, and its IPv4 one when it has one, which a
      # list prefers.
      private def announce6(ttl : UInt32) : Nil
        socket = @socket6
        return unless socket
        @interfaces6.each do |interface|
          send6(socket, interface, response_packet(advert6(interface), ttl), Socket::IPAddress.new(GROUP_V6, PORT))
        end
      end

      private def advert6(interface : Interface6) : Advert
        v4 = @interfaces.find { |i| i.name == interface.name }
        v4 ? @advert.at(v4.address, interface.address) : @advert.at(interface.address)
      end

      private def send6(socket : UDPSocket, interface : Interface6, packet : Message::Packet, to : Socket::IPAddress) : Nil
        socket.multicast_interface(interface.index.to_u32)
        socket.send(Message.encode(packet), to: to)
      rescue ex : IO::Error
        @send_failures += 1
        log("could not send on #{interface.name}: #{ex.message}")
      end

      private def run6 : Nil
        socket = @socket6
        return unless socket
        buffer = Bytes.new(Message::MAX_PACKET)
        while @running
          begin
            size, from = socket.receive(buffer)
          rescue IO::Error
            break
          end
          handle6(socket, buffer[0, size], from)
        end
      end

      # As `#handle`, over IPv6. An asker counts as on the link when its
      # address is link-local and was heard on a joined interface, or is
      # inside one of that interface's prefixes.
      private def handle6(socket : UDPSocket, bytes : Bytes, from : Socket::IPAddress) : Nil
        packet = Message.decode(bytes)
        return if packet.response?
        wanted = packet.questions.find do |question|
          Name.equal?(question.name, Discovery.service_name) &&
            (question.type == Message::TYPE_PTR || question.type == Message::TYPE_ANY)
        end
        return unless wanted
        interface = @interfaces6.find(&.on_link?(from))
        unless interface
          @off_link += 1
          log("ignored a question from #{from}: not on a directly attached subnet")
          return
        end
        reply = response_packet(advert6(interface), TTL)
        send6(socket, interface, reply, wanted.unicast ? from : Socket::IPAddress.new(GROUP_V6, PORT))
        @answers += 1
        log("answered #{from} about #{Discovery.service_name}")
      rescue ex : Refused
        @refusals += 1
        log("refused a packet from #{from}: #{ex.message}")
      end
    end
  end
end
