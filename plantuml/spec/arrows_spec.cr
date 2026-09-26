require "./spec_helper"

# Area 03, formal-spec/03-arrows-and-messages.md: one example per row of
# its *Where burl differs* table that was fixed, named for the row and
# asserting the oracle's answer (the transcript `Tn` it cites).

private def parse(source : String)
  PlantUML.parse(source)
end

private def msg(line : String) : PlantUML::Message
  d = PlantUML.parse(line)
  d.unsupported.should eq [] of PlantUML::Unsupported
  d.messages.size.should eq 1
  d.messages.first
end

private def refused(line : String)
  d = PlantUML.parse(line)
  d.renderable?.should be_false
  d.messages.should be_empty
  d.unsupported.size.should eq 1
  d.unsupported.first.line_number.should eq 1
  d.unsupported.first.source.should eq line
end

describe "area 03: arrows and messages" do
  describe "the head model" do
    it "D1: o adds a circle and keeps the head beside it (T23, T26, T36, T117, T131)" do
      a = msg("A ->o B").arrow
      a.right_head.should eq PlantUML::Head::Open
      a.right_circle?.should be_true
      a.left_circle?.should be_false

      a = msg("A o->o B").arrow
      {a.left_head, a.left_circle?, a.right_head, a.right_circle?}.should eq({PlantUML::Head::Circle, true, PlantUML::Head::Open, true})

      a = msg("A o<->o B").arrow
      {a.left_head, a.left_circle?, a.right_head, a.right_circle?}.should eq({PlantUML::Head::Open, true, PlantUML::Head::Open, true})

      a = msg("A ->>o B").arrow
      {a.right_head, a.right_circle?}.should eq({PlantUML::Head::Thin, true})

      a = msg("A -->o B").arrow
      {a.style, a.right_head, a.right_circle?}.should eq({PlantUML::LineStyle::Dotted, PlantUML::Head::Open, true})
    end

    it "D1: an o at an end with no head is that end's only glyph (T25)" do
      a = msg("A o-> B").arrow
      {a.left_head, a.left_circle?, a.right_head}.should eq({PlantUML::Head::Circle, true, PlantUML::Head::Open})
    end

    it "D1: an edge message's o keeps the head too (T96, T97)" do
      a = msg("[->o A : x").arrow
      {a.right_head, a.right_circle?}.should eq({PlantUML::Head::Open, true})
      a = msg("A ->o] : y").arrow
      {a.right_head, a.right_circle?}.should eq({PlantUML::Head::Open, true})
      a = msg("A o->] : x").arrow
      {a.left_head, a.left_circle?, a.right_head}.should eq({PlantUML::Head::Circle, true, PlantUML::Head::Open})
    end

    it "D2: a half head on the left end is the bottom half for \\ and the top for / (T14, T15)" do
      msg("A \\- B").arrow.left_head.should eq PlantUML::Head::HalfBottom
      msg("A /- B").arrow.left_head.should eq PlantUML::Head::HalfTop
      # the right end is unchanged (T12, T13)
      msg("A -\\ B").arrow.right_head.should eq PlantUML::Head::HalfTop
      msg("A -/ B").arrow.right_head.should eq PlantUML::Head::HalfBottom
    end

    it "D2: an edge message's half follows the side it is drawn on (T140, T98)" do
      msg("A \\-] : x").arrow.left_head.should eq PlantUML::Head::HalfBottom
      msg("[-\\ A : y").arrow.right_head.should eq PlantUML::Head::HalfTop
      msg("[-/ A : z").arrow.right_head.should eq PlantUML::Head::HalfBottom
    end

    it "D3: only the right head of /-\\ and \\-/ is halved (T20, T21)" do
      a = msg("A /-\\ B").arrow
      {a.left_head, a.right_head, a.direction}.should eq({PlantUML::Head::Open, PlantUML::Head::HalfTop, PlantUML::Direction::Bidirectional})
      a = msg("A \\-/ B").arrow
      {a.left_head, a.right_head}.should eq({PlantUML::Head::Open, PlantUML::Head::HalfBottom})
    end

    it "D4: a doubled slash is one open (async) barb (T16-T19, T130)" do
      msg("A -\\\\ B").arrow.right_head.should eq PlantUML::Head::ThinHalfTop
      msg("A -// B").arrow.right_head.should eq PlantUML::Head::ThinHalfBottom
      msg("A \\\\- B").arrow.left_head.should eq PlantUML::Head::ThinHalfBottom
      msg("A //- B").arrow.left_head.should eq PlantUML::Head::ThinHalfTop
      a = msg("A --\\\\ B : x").arrow
      {a.style, a.right_head}.should eq({PlantUML::LineStyle::Dotted, PlantUML::Head::ThinHalfTop})
    end

    it "D5: x- is a cross at the source and a filled head at the target (T29)" do
      a = msg("A x- B").arrow
      {a.left_head, a.right_head, a.direction}.should eq({PlantUML::Head::Cross, PlantUML::Head::Open, PlantUML::Direction::LeftToRight})
    end

    it "keeps every head the transcripts agreed on (T22, T24, T27, T28, T34, T35, T37, T38)" do
      {
        "A ->x B"   => {PlantUML::Head::None, PlantUML::Head::Cross},
        "A x-> B"   => {PlantUML::Head::Cross, PlantUML::Head::Open},
        "A x->x B"  => {PlantUML::Head::Cross, PlantUML::Head::Cross},
        "A -x B"    => {PlantUML::Head::None, PlantUML::Head::Cross},
        "A <-x B"   => {PlantUML::Head::Open, PlantUML::Head::Cross},
        "A x<- B"   => {PlantUML::Head::Cross, PlantUML::Head::None},
        "A <->x B"  => {PlantUML::Head::Open, PlantUML::Head::Cross},
        "A x<->x B" => {PlantUML::Head::Cross, PlantUML::Head::Cross},
        "A <<- B"   => {PlantUML::Head::Thin, PlantUML::Head::None},
        "A <<->> B" => {PlantUML::Head::Thin, PlantUML::Head::Thin},
      }.each do |line, (left, right)|
        a = msg(line).arrow
        {line, a.left_head, a.right_head}.should eq({line, left, right})
      end
    end
  end

  describe "the legality predicate and the bracket" do
    it "D8: an arrow with no head, half head or x is refused (T30-T33, T122, T101)" do
      ["A -o B", "A o- B", "A - B", "A -- B", "A -[#red]- B", "[- A : x"].each do |line|
        refused(line)
      end
    end

    it "D9: [dashed] and [dotted] make the line dotted whatever the dash count (T46, T47, T49)" do
      msg("A -[dashed]> B").arrow.style.should eq PlantUML::LineStyle::Dotted
      msg("A -[dotted]> B").arrow.style.should eq PlantUML::LineStyle::Dotted
      a = msg("A -[#red,dashed]> B").arrow
      {a.style, a.color}.should eq({PlantUML::LineStyle::Dotted, "#red,dashed"})
      # bold changes nothing (T44, T45)
      msg("A -[bold]> B").arrow.style.should eq PlantUML::LineStyle::Solid
    end

    it "D9: [hidden] is recorded on the arrow and the message keeps its place (T48)" do
      d = parse("A -[hidden]> B\nA -> B : visible")
      d.renderable?.should be_true
      d.messages.map(&.arrow.hidden?).should eq [true, false]
    end

    it "D10: a bracket keyword that is not a colour, a colour with no #, and ; are refused (T50, T51, T52, T126)" do
      ["A -[plain]> B", "A -[thickness=3]> B", "A -[red]> B", "A -[#red;#blue]> B : x"].each do |line|
        refused(line)
      end
    end
  end
end
