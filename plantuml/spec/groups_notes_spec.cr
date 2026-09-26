require "spec"
require "../src/plantuml"

# Area 05 (formal-spec/05-groups-notes-dividers.md): one example per row
# of its *Where burl differs* table that was fixed, each asserting the
# oracle's answer (PlantUML 1.2026.3) and naming the row (D<n>) and the
# transcript (T<n>) it was read off.

private def parse(source : String)
  PlantUML.parse(source)
end

private def reasons(d)
  d.unsupported.map { |u| {u.line_number, u.construct, u.reason} }
end

describe "area 05: groups, notes, dividers" do
  describe "ref" do
    it "closes a multi-line ref on a bare end and keeps what follows (D12, T34)" do
      d = parse("@startuml\nA -> B : m1\nref over A, B\n  bare end closes it\nend\nA -> B : m2\n@enduml")
      d.messages.map(&.label).should eq ["m1", "m2"]
      d.complete?.should be_true
      reasons(d).should eq [{3, "ref", PlantUML::Unsupported::Reason::NotImplemented}]
    end

    it "closes a multi-line ref on endref and on end ref (D12, T39, T30)" do
      d = parse("@startuml\nref over A\n  x\nendref\nref over A\n  y\nend ref\nA -> B : m\n@enduml")
      d.messages.size.should eq 1
      d.unsupported.map(&.line_number).should eq [2, 5]
    end

    it "refuses an unclosed multi-line ref on its opening line and keeps the rest (D12, T38)" do
      d = parse("@startuml\nA -> B : m1\nref over A, B\n  never closed\n@enduml")
      d.complete?.should be_true
      reasons(d).first.should eq({3, "ref", PlantUML::Unsupported::Reason::OutOfScope})
    end

    it "refuses ref without over as out of scope, because the oracle rejects it (D13, T37)" do
      d = parse("@startuml\nA -> B : m1\nref A, B : no over\n@enduml")
      reasons(d).should eq [{3, "ref", PlantUML::Unsupported::Reason::OutOfScope}]
    end
  end
end
