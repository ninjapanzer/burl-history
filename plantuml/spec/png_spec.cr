require "./spec_helper"
require "compress/zlib"
require "file_utils"
require "digest/crc32"
require "../src/plantuml/render"
require "../src/plantuml/png"
require "../src/plantuml/cli"

# Plan 318 slice 10a: PNG from the shard's own display list, rasterised
# in Crystal with stored deflate (Paul, 2026-10-04, ruling L: "Pure-
# Crystal rasteriser"). These read the file back with Crystal's own zlib
# and CRC, a decoder the shard does not link, so a writer bug cannot hide
# behind the same code reading it; `checks.plantuml-png-raster` compares
# the pixels with an SVG rasteriser.
module PNGSpec
  P02 = "@startuml\n!pragma teoz true\nAlice -> Bob : hello\n@enduml\n"

  record Image, width : Int32, height : Int32, rgb : Bytes, chunks : Array({String, Bytes})

  def self.decode(png : Bytes) : Image
    png[0, 8].should eq(Bytes[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    chunks = [] of {String, Bytes}
    o = 8
    while o < png.size
      len = IO::ByteFormat::BigEndian.decode(UInt32, png[o, 4]).to_i
      type = String.new(png[o + 4, 4])
      data = png[o + 8, len]
      crc = IO::ByteFormat::BigEndian.decode(UInt32, png[o + 8 + len, 4])
      crc.should eq(Digest::CRC32.checksum(png[o + 4, 4 + len]))
      chunks << {type, data}
      o += 12 + len
    end
    ihdr = chunks.first[1]
    w = IO::ByteFormat::BigEndian.decode(UInt32, ihdr[0, 4]).to_i
    h = IO::ByteFormat::BigEndian.decode(UInt32, ihdr[4, 4]).to_i
    ihdr[8, 5].should eq(Bytes[8, 2, 0, 0, 0])
    raw = inflate(chunks.select(&.[0].==("IDAT")).map(&.[1]).reduce(Bytes.empty) { |a, b| concat(a, b) })
    raw.size.should eq((w * 3 + 1) * h)
    rgb = Bytes.new(w * h * 3)
    h.times do |y|
      raw[y * (w * 3 + 1)].should eq(0) # filter None
      raw[y * (w * 3 + 1) + 1, w * 3].copy_to(rgb + y * w * 3)
    end
    Image.new(w, h, rgb, chunks)
  end

  def self.inflate(b : Bytes) : Bytes
    Compress::Zlib::Reader.open(IO::Memory.new(b)) { |r| r.getb_to_end }
  end

  def self.concat(a : Bytes, b : Bytes) : Bytes
    c = Bytes.new(a.size + b.size)
    a.copy_to(c)
    b.copy_to(c + a.size)
    c
  end

  def self.pixel(img : Image, x : Int32, y : Int32) : {UInt8, UInt8, UInt8}
    i = (y * img.width + x) * 3
    {img.rgb[i], img.rgb[i + 1], img.rgb[i + 2]}
  end

  def self.cli(args : Array(String), source : String) : {Int32, Bytes, String}
    o, e = IO::Memory.new, IO::Memory.new
    rc = PlantUML::CLI.run(args, IO::Memory.new(source), o, e)
    {rc, o.to_slice, e.to_s}
  end

  def self.page(source : String) : PlantUML::Render::DL::Document
    PlantUML::Render::Page.build(PlantUML::Render::Layout.compute(PlantUML.parse(source)))
  end
end

describe "PNG from the display list (slice 10a)" do
  it "is p02 at 116x137, the SVG's canvas minus one, as plantuml -tpng -pipe writes it" do
    rc, png, _ = PNGSpec.cli(["-tpng", "-pipe"], PNGSpec::P02)
    rc.should eq(0)
    img = PNGSpec.decode(png)
    {img.width, img.height}.should eq({116, 137})
    img.chunks.map(&.[0]).should eq(%w(IHDR iTXt IDAT IEND))
  end

  it "carries the block's text in an iTXt plantuml chunk, as the oracle does" do
    _, png, _ = PNGSpec.cli(["-tpng", "-pipe"], PNGSpec::P02)
    itxt = PNGSpec.decode(png).chunks.find!(&.[0].==("iTXt"))[1]
    String.new(itxt[0, 9]).should eq("plantuml\0")
    itxt[9, 4].should eq(Bytes[1, 0, 0, 0]) # compressed, zlib, no language, no translation
    String.new(PNGSpec.inflate(itxt[13..])).should eq("#{PNGSpec::P02}\n#{PlantUML::VERSION}")
  end

  # What the SVG says p02 draws, read at pixels the shapes cover wholly.
  it "draws what the SVG shows: white ground, the head's fill and border, lifeline dashes, the arrow, the text" do
    _, png, _ = PNGSpec.cli(["-tpng", "-pipe"], PNGSpec::P02)
    img = PNGSpec.decode(png)
    white = {255_u8, 255_u8, 255_u8}
    PNGSpec.pixel(img, 2, 2).should eq(white)
    PNGSpec.pixel(img, 115, 136).should eq(white)
    # Alice's head: #E2E2F0 at 10..54.79 x 10..43.07, its 0.5 border at x 10.
    PNGSpec.pixel(img, 12, 40).should eq({0xE2_u8, 0xE2_u8, 0xF0_u8})
    PNGSpec.pixel(img, 10, 25)[0].should be < 0xE2
    # Alice's lifeline at x 32.39, dashed 5,5 from y 44.07: on at 45, off at 51.
    PNGSpec.pixel(img, 32, 45)[0].should be < 240
    PNGSpec.pixel(img, 32, 51).should eq(white)
    # The shaft at y 75.77 between 32.39 and 85.33, and the head filled.
    PNGSpec.pixel(img, 50, 75)[0].should be < 200
    PNGSpec.pixel(img, 80, 75)[0].should be < 100
    # `hello`: ink in its box, none above the cap height.
    ink = (40..70).sum { |x| (58..69).count { |y| PNGSpec.pixel(img, x, y)[0] < 128 } }
    ink.should be > 20
    (40..70).count { |x| PNGSpec.pixel(img, x, 50)[0] < 250 }.should eq(0)
  end

  it "is the same image whichever way it is asked for: pipe, file, and the list painted directly" do
    piped = PNGSpec.cli(["-tpng", "-pipe"], PNGSpec::P02)[1]
    direct = PlantUML::PNG.from_list(PNGSpec.page(PNGSpec::P02), PlantUML::CLI.png_source(PNGSpec::P02))
    piped.should eq(direct)
    dir = File.tempname("png-spec")
    Dir.mkdir_p(dir)
    begin
      File.write(File.join(dir, "p02.puml"), PNGSpec::P02)
      o, e = IO::Memory.new, IO::Memory.new
      PlantUML::CLI.run(["-tpng", File.join(dir, "p02.puml")], IO::Memory.new, o, e).should eq(0)
      Dir.children(dir).sort.should eq(%w(p02.png p02.puml))
      PNGSpec.decode(File.read(File.join(dir, "p02.png")).to_slice).width.should eq(116)
    ensure
      FileUtils.rm_rf(dir)
    end
  end

  it "draws a refused diagram as the refusal picture, exit 200" do
    rc, png, err = PNGSpec.cli(["-tpng", "-pipe"], "@startuml\nA -> B\nfoo bar baz\n@enduml\n")
    rc.should eq(200)
    err.lines[0, 2].should eq(["ERROR", "2"])
    img = PNGSpec.decode(png)
    doc = PlantUML::CLI.refusal_list(PlantUML::CLI::Refusal.new("foo bar baz", 3, "x"))
    img.width.should be > 100
    # Black text on white: some ink, and the ground white.
    PNGSpec.pixel(img, 1, 1).should eq({255_u8, 255_u8, 255_u8})
    (0...img.width).sum { |x| (0...img.height).count { |y| PNGSpec.pixel(img, x, y)[0] < 128 } }.should be > 50
    doc.kind.should eq("REFUSED")
  end

  # Bold and italic are slice 10b's; until then a page with either is
  # refused by name rather than drawn regular.
  it "refuses bold and italic text by name, and draws the same run regular" do
    bold = PlantUML::Render::DL::Text.new("b", 2.0, 15.0, 16.0, nil, weight: 700)
    italic = PlantUML::Render::DL::Text.new("b", 2.0, 15.0, 16.0, nil, style: "italic")
    regular = PlantUML::Render::DL::Text.new("b", 2.0, 15.0, 16.0, nil)
    {bold => "bold text", italic => "italic text"}.each do |t, construct|
      expect_raises(PlantUML::PNG::NotDrawn, construct) do
        PlantUML::PNG.from_list(PlantUML::Render::DL::Document.new(20, 20, [t] of PlantUML::Render::DL::Prim))
      end
    end
    PNGSpec.decode(PlantUML::PNG.from_list(PlantUML::Render::DL::Document.new(20, 20, [regular] of PlantUML::Render::DL::Prim))).width.should eq(19)
  end

  # Colours are read exactly as the list carries them; the control is that
  # both cases of a well-formed one are drawn.
  it "refuses a colour that is not # and six hex digits, by name, and draws one that is" do
    rect = ->(fill : String) { PlantUML::Render::DL::Rect.new(1.0, 1.0, 5.0, 5.0, PlantUML::Render::DL::Paint.new(fill: fill)) }
    page = ->(fill : String) { PlantUML::Render::DL::Document.new(10, 10, [rect.call(fill)] of PlantUML::Render::DL::Prim) }
    ["#FFF", "FFFFFF", "#GGGGGG", "red", "#FFFFFF ", "#FFFFFFFF", ""].each do |bad|
      expect_raises(PlantUML::PNG::NotDrawn, "a colour #{bad}") { PlantUML::PNG.from_list(page.call(bad)) }
    end
    {"#E2E2F0", "#e2e2f0"}.each do |good|
      PNGSpec.pixel(PNGSpec.decode(PlantUML::PNG.from_list(page.call(good))), 3, 3).should eq({0xE2_u8, 0xE2_u8, 0xF0_u8})
    end
  end

  it "splits image data over stored blocks of at most 65,535 bytes, the last one final" do
    z = PlantUML::PNG::Writer.zlib(Bytes.new(70_000, 7_u8))
    z[2].should eq(0) # not final
    IO::ByteFormat::LittleEndian.decode(UInt16, z[3, 2]).should eq(65_535)
    z[2 + 5 + 65_535].should eq(1) # final
    PNGSpec.inflate(z).should eq(Bytes.new(70_000, 7_u8))
  end
end
