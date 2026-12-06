require "../trace"
require "../discovery/interfaces"

module Burl
  module Serve
    # Reports which interfaces discovery chose as a span, so the rule
    # plan 411 slice D3 replaced -- one interface, the one the routing
    # table picks for the group -- can be checked against what each host
    # actually had (Work guidance, "A tool that decides reports its
    # decisions"). It lives here, not in `discovery/`, because that tree
    # builds with no shards and the tracer is one.
    #
    # The span carries interface names and counts, never an address
    # (ADR-0044 §3). `routed_would_miss` is how many of the joined
    # interfaces announcing on the routed one alone would have left out.
    module DiscoveryTrace
      def self.report(who : String, choice : Discovery::Interfaces::Choice, routed : String?) : Nil
        attributes = Burl::OTel::Attributes{
          "burl.discovery.who"          => who,
          "burl.discovery.joined_count" => choice.joined.size,
        }
        attributes["burl.discovery.joined"] = choice.joined.map(&.name.as(Burl::OTel::AttributeValue))
        attributes["burl.discovery.skipped"] = choice.skipped.map { |s| "#{s.name}: #{s.reason}".as(Burl::OTel::AttributeValue) }
        # The IPv6 half (plan 411 slice D4): which interfaces have IPv6, and
        # how many announce only a link-local address.
        attributes["burl.discovery.joined_v6"] = choice.joined6.map(&.name.as(Burl::OTel::AttributeValue))
        attributes["burl.discovery.v6_link_local_only"] = choice.joined6.count { |i| i.address == i.link_local }
        routed_interface = routed && choice.joined.find { |i| i.address == routed }
        attributes["burl.discovery.routed_joined"] = !routed_interface.nil?
        attributes["burl.discovery.routed_would_miss"] = choice.joined.size - (routed_interface ? 1 : 0)
        Trace.tracer.span("burl.discovery.interfaces", attributes) { }
      end
    end

    Discovery::Interfaces.reporter = ->(who : String, choice : Discovery::Interfaces::Choice, routed : String?) {
      DiscoveryTrace.report(who, choice, routed)
    }
  end
end
