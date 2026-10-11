require "./spec_helper"
require "../src/plantuml/render"
require "./svg_geometry"

# `scale` and `skinparam dpi` (07, T67-T73; plan 318, lane-puml-geom6):
# the page drawn larger or smaller, uniformly (`OutputScale`,
# `DL::Document#scaled`). Each source against the oracle's own SVG,
# recorded 2026-10-11 under teoz: on 1.2026.3 (`o3/scale-*.svg`, a
# diagram on which the two versions agree but for ruling I's places,
# none of which it draws) and, for pages, on 1.2026.8 (`o8/`). Measured
# on both versions: every number below agrees between them.
module ScaleSpec
  BODY = "participant Alice\nparticipant Bob\nparticipant Carol\nAlice -> Bob : hello world\nactivate Bob\n" \
         "note right of Bob : a note\nBob --> Alice : ok\ndeactivate Bob\n== div ==\n...\ngroup g [lbl]\n" \
         "Alice -> Carol : in\nend\nref over Alice, Bob : r\nhnote over Carol : h\nAlice -> Alice : self"

  def self.pages(src : String) : Array(String)
    PlantUML::Render::Svg.render_pages(PlantUML.parse("@startuml\n!pragma teoz true\n#{src}\n@enduml\n"))
  end

  def self.fixture(dir : String, name : String) : String
    File.read(Path[__DIR__, "fixtures", "render", dir, "#{name}.svg"])
  end

  # What `SvgGeometry` does not compare and a scale changes: the canvas's
  # `viewBox` and `style` sizes, and each element's font size,
  # `textLength`, stroke width and dash. nil when they agree to 0.001.
  def self.scaled_difference(a : String, b : String) : String?
    ra, rb = OracleSvg.parse(a), OracleSvg.parse(b)
    {"viewBox"}.each { |k| return "the canvas's #{k}: #{ra[k]} against #{rb[k]}" unless ra[k] == rb[k] }
    sizes = ->(s : String) { s.scan(/(width|height):(\d+)px/).map(&.[0]) }
    return "the canvas's style: #{ra["style"]} against #{rb["style"]}" unless sizes.call(ra["style"]) == sizes.call(rb["style"])
    SvgGeometry.elements(a).zip(SvgGeometry.elements(b)).each_with_index do |(p, q), i|
      {"font-size", "textLength", "style"}.each do |k|
        u, v = p[k]?.try { |s| numbers(k, s) }, q[k]?.try { |s| numbers(k, s) }
        next if u.nil? && v.nil?
        # 1.2026.8 writes no `textLength` on a one-character text, scaled
        # or not (`A`, `x`: measured 2026-10-11).
        next if k == "textLength" && (u.nil? || v.nil?)
        unless u && v && u.size == v.size && u.zip(v).all? { |x, y| (x - y).abs <= SvgGeometry::TOLERANCE }
          return "element #{i} <#{p.name}>: #{k} #{p[k]?} against #{q[k]?}"
        end
      end
    end
    nil
  end

  # The lengths an attribute holds: of a `style`, its stroke width and
  # dash only (a colour is not a length, and 1.2026.8's polygons add a
  # miter limit of 10 that no scale touches).
  private def self.numbers(k : String, s : String) : Array(Float64)
    s = s.scan(/stroke-(?:width|dasharray):[^;]*/).join(' ', &.[0]) if k == "style"
    s.scan(/-?\d+(?:\.\d+)?/).map(&.[0].to_f)
  end
end

describe "scale and dpi" do
  {
    "plain"             => "",
    "2"                 => "scale 2",
    "half"              => "scale 0.5",
    "7-3"               => "scale 7/3",
    "300-width"         => "scale 300 width",
    "250-height"        => "scale 250 height",
    "300x200"           => "scale 300*200",
    "max-120-width"     => "scale max 120 width",
    "dpi-150"           => "skinparam dpi 150",
    "dpi-200-scale-1.3" => "skinparam dpi 200\nscale 1.3",
  }.each do |file, line|
    it "draws #{line.inspect} as the oracle does (scale-#{file})" do
      svg = ScaleSpec.pages("#{line}\n#{ScaleSpec::BODY}").first
      recorded = ScaleSpec.fixture("o3", "scale-#{file}")
      SvgGeometry.difference(recorded, svg).should be_nil
      ScaleSpec.scaled_difference(recorded, svg).should be_nil
    end
  end

  # 1.2026.8 (ruling I draws newpage as pages): each page is fitted to
  # 200 high from its own height, 149 and 215 drawn unscaled.
  it "takes each page's own factor" do
    pages = ScaleSpec.pages("scale 200 height\nA -> B : x\nnewpage\nA -> B : y\nB -> A : z\nA -> B : w")
    pages.size.should eq(2)
    {"", "-p2"}.each_with_index do |p, i|
      recorded = ScaleSpec.fixture("o8", "scale-200-height-pages#{p}")
      SvgGeometry.difference(recorded, pages[i]).should be_nil
      ScaleSpec.scaled_difference(recorded, pages[i]).should be_nil
    end
  end

  # Measured on both versions, 2026-10-11, on `A -> B : hello` (97x138):
  # each of these draws 97x138, as with no dpi; `dpi 192` then `dpi 48`
  # draws at 48, and `scale 2` then `scale 3` at 3; `scale 2` with
  # `dpi 192` draws at 4 whichever comes first.
  it "reads dpi and scale as the oracle does" do
    plain = ScaleSpec.pages("A -> B : hello")
    {"0", "-5", "150.5", "96.0", "abc", "96"}.each do |v|
      ScaleSpec.pages("skinparam dpi #{v}\nA -> B : hello").should eq(plain)
    end
    ScaleSpec.pages("skinparam dpi 192\nskinparam dpi 48\nA -> B : hello").should eq(ScaleSpec.pages("scale 0.5\nA -> B : hello"))
    ScaleSpec.pages("scale 2\nscale 3\nA -> B : hello").should eq(ScaleSpec.pages("scale 3\nA -> B : hello"))
    four = ScaleSpec.pages("scale 4\nA -> B : hello")
    ScaleSpec.pages("skinparam dpi 192\nscale 2\nA -> B : hello").should eq(four)
    ScaleSpec.pages("scale 2\nskinparam dpi 192\nA -> B : hello").should eq(four)
    ScaleSpec.pages("scale .5\nA -> B : hello").should eq(ScaleSpec.pages("scale 0.5\nA -> B : hello"))
    ScaleSpec.pages("scale 2.\nA -> B : hello").should eq(ScaleSpec.pages("scale 2\nA -> B : hello"))
    # `max` never draws larger: the plain canvas, on both versions.
    {"scale max 300 width", "scale max 300 height", "scale max 1000*1000"}.each do |s|
      ScaleSpec.pages("#{s}\nA -> B : hello").should eq(plain)
    end
  end

  it "draws with defaultFontSize and defaultTextAlignment, which a scale carries no text to refuse" do
    ScaleSpec.pages("skinparam defaultFontSize 20\nscale 2\nA -> B : hello").first.should contain(%(font-size="40"))
    ScaleSpec.pages("skinparam defaultTextAlignment center\nscale 2\nA -> B : hello").size.should eq(1)
  end
end
