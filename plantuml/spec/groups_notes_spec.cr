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
  describe "notes" do
    it "reads a colon with no text as a one-line empty note and keeps the rest (D20, T58)" do
      d = parse("@startuml\nA -> B : m1\nnote over A :\nA -> B : m2\n@enduml")
      d.renderable?.should be_true
      d.messages.size.should eq 2
      d.notes.map(&.text).should eq [""]
    end

    it "reads a note stereotype as styling, not as part of the participant (D19, T57)" do
      d = parse("@startuml\nA -> B : m1\nnote over A <<warn>> : x\nnote <<info>> left of B : y\n@enduml")
      d.participants.map(&.id).should eq ["A", "B"]
      d.notes.map(&.participants).should eq [["A"], ["B"]]
      d.notes.map(&.stereotype).should eq ["warn", "info"]
      d.notes.map(&.text).should eq ["x", "y"]
    end

    it "refuses note over three participants, as the oracle does (D14, T49)" do
      d = parse("@startuml\nA -> B : m1\nnote over A, B, C : three\n@enduml")
      reasons(d).should eq [{3, "note", PlantUML::Unsupported::Reason::OutOfScope}]
      d.participant?("C").should be_nil
    end

    it "refuses a note on the diagram's edge, as the oracle does (D17, T54)" do
      d = parse("@startuml\n[-> A : m1\nnote left of [ : on the edge\n@enduml")
      reasons(d).should eq [{3, "note", PlantUML::Unsupported::Reason::OutOfScope}]
    end

    it "refuses note over with no participant, as the oracle does (D24, T93)" do
      d = parse("@startuml\nA -> B : m1\nnote over : nobody\n@enduml")
      reasons(d).should eq [{3, "note", PlantUML::Unsupported::Reason::OutOfScope}]
    end

    it "reads note left A without of as left of A (D23, T92)" do
      d = parse("@startuml\nA -> B : m1\nnote left A : x\nnote right B\n  y\nend note\n@enduml")
      d.notes.map { |n| {n.position, n.participants} }.should eq [
        {PlantUML::NotePosition::LeftOf, ["A"]},
        {PlantUML::NotePosition::RightOf, ["B"]},
      ]
    end

    it "reads note across, one-line and as a block, and refuses accross by the oracle's message (D15, T50, T51)" do
      d = parse("@startuml\nA -> B : m1\nnote across : x\nnote across\n  y\nend note\nnote accross : z\n@enduml")
      d.notes.map { |n| {n.position, n.participants, n.text} }.should eq [
        {PlantUML::NotePosition::Across, [] of String, "x"},
        {PlantUML::NotePosition::Across, [] of String, "y"},
      ]
      reasons(d).should eq [{7, "note", PlantUML::Unsupported::Reason::OutOfScope}]
      d.unsupported.first.detail.not_nil!.should contain "Use 'across' instead of 'accross'"
    end

    it "reads note top and note bottom as arrow notes (D22, T60)" do
      d = parse("@startuml\nA -> B : m1\nnote top : t\nnote bottom\n  b\nend note\n@enduml")
      d.notes.map { |n| {n.position, n.participants} }.should eq [
        {PlantUML::NotePosition::Top, [] of String},
        {PlantUML::NotePosition::Bottom, [] of String},
      ]
      d.renderable?.should be_true
    end

    it "reads a leading / or & as a note merged onto the previous note's row (D18, T56)" do
      d = parse("@startuml\nA -> B : m1\nnote left of A : first\n/ note right of B : slash\n& note over A : amp\n@enduml")
      d.notes.map(&.merged?).should eq [false, true, true]
      d.renderable?.should be_true
    end

    it "does not close a note on end with two spaces before note, and refuses the unclosed note (D30, T98)" do
      d = parse("@startuml\nA -> B : m1\nnote over A\n  body\nend  note\nA -> B : m2\n@enduml")
      d.renderable?.should be_false
      reasons(d).first.should eq({3, "note", PlantUML::Unsupported::Reason::OutOfScope})
      d.messages.size.should eq 2
    end

    it "refuses an unclosed note on its opening line and keeps the rest (T63)" do
      d = parse("@startuml\nA -> B : m1\nnote over A\n  never closed\nA -> B : m2\n@enduml")
      d.complete?.should be_true
      reasons(d).first.should eq({3, "note", PlantUML::Unsupported::Reason::OutOfScope})
      d.messages.size.should eq 2
    end

    it "closes any note on any closer, and on endnote (G19, T53)" do
      d = parse("@startuml\nnote over A\n  a\nendnote\nhnote over A\n  h\nend note\nrnote over A\n  r\nend rnote\n@enduml")
      d.notes.map(&.text).should eq ["a", "h", "r"]
      d.renderable?.should be_true
    end

    it "removes only the indentation a block note's lines share (D31, T99)" do
      d = parse("@startuml\nA -> B : m1\nnote over A\n\n    four\n\n  two\nend note\n@enduml")
      d.notes.first.text.should eq "\n  four\n\ntwo"
    end

    it "refuses a link on a note as not implemented" do
      d = parse("@startuml\nA -> B : m1\nnote over A [[http://example.com]] : linked\n@enduml")
      reasons(d).should eq [{3, "note", PlantUML::Unsupported::Reason::NotImplemented}]
    end
  end
end
