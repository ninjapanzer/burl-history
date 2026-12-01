require "./spec_helper"
require "compress/zlib"
require "digest/crc32"
require "../src/burl_ui/texture_cache"

# A TextureCache that counts the times the decoder is reached. A refused
# image never reaches GL, so no window is needed.
private class CountingCache < Burl::UI::TextureCache
  getter decodes = 0

  protected def load_image(hint : String, raw : Bytes) : Raylib::Image
    @decodes += 1
    super
  end

  def try(filename : String, bytes : Bytes) : Burl::UI::ImageEntry
    decode(filename, -> { bytes.as(Bytes?) })
  end
end

# A PNG whose header declares w by h and whose pixel data is one zlib
# stream of zeros, so the file is small and the declared image is not.
private def tc_png(w : Int32, h : Int32) : Bytes
  io = IO::Memory.new
  io.write Bytes[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
  ihdr = IO::Memory.new
  ihdr.write_bytes(w.to_u32, IO::ByteFormat::BigEndian)
  ihdr.write_bytes(h.to_u32, IO::ByteFormat::BigEndian)
  ihdr.write Bytes[8, 0, 0, 0, 0] # 8-bit grey, no interlace
  tc_chunk(io, "IHDR", ihdr.to_slice)
  raw = IO::Memory.new
  zero_row = Bytes.new(w + 1)
  h.times { raw.write zero_row }
  z = IO::Memory.new
  Compress::Zlib::Writer.open(z) { |zw| zw.write raw.to_slice }
  tc_chunk(io, "IDAT", z.to_slice)
  tc_chunk(io, "IEND", Bytes.empty)
  io.to_slice
end

private def tc_chunk(io : IO, kind : String, data : Bytes) : Nil
  io.write_bytes(data.size.to_u32, IO::ByteFormat::BigEndian)
  body = IO::Memory.new
  body << kind
  body.write data
  io.write body.to_slice
  io.write_bytes(Digest::CRC32.checksum(body.to_slice), IO::ByteFormat::BigEndian)
end

describe "TextureCache refuses on the header, before it decodes" do
  it "does not reach the decoder for a PNG that declares more than MAX_PIXELS" do
    cache = CountingCache.new
    big = tc_png(8200, 8200) # 67.2 million texels, past the 64 million cap
    cache.try("huge.png", big).should eq(Burl::UI::ImageFailure::Undecodable)
    cache.decodes.should eq(0)
  end

  it "still reaches the decoder for an image under the cap (the control)" do
    cache = CountingCache.new
    cache.try("small.png", tc_png(8, 8))
    cache.decodes.should eq(1)
  end
end

describe Burl::UI::ImageHeader do
  it "reads the declared size of each of the four formats" do
    Burl::UI::ImageHeader.dimensions(tc_png(7, 5)).should eq({7_i64, 5_i64})

    # JPEG: SOI, an APP0 segment to skip, then SOF0 (height 300, width 400).
    jpeg = Bytes[0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x04, 0x00, 0x00,
      0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x01, 0x2C, 0x01, 0x90, 0x01, 0x01, 0x11, 0x00]
    Burl::UI::ImageHeader.dimensions(jpeg).should eq({400_i64, 300_i64})

    # BMP, BITMAPINFOHEADER: width 640, height -480 (top-down).
    bmp = Bytes.new(54)
    bmp[0] = 0x42_u8; bmp[1] = 0x4D_u8
    bmp[14] = 40_u8
    bmp[18] = 0x80_u8; bmp[19] = 0x02_u8
    h = (-480).to_u32!
    4.times { |i| bmp[22 + i] = ((h >> (8 * i)) & 0xFF).to_u8 }
    Burl::UI::ImageHeader.dimensions(bmp).should eq({640_i64, 480_i64})

    # GIF: logical screen 30000 by 20000.
    gif = Bytes[0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x30, 0x75, 0x20, 0x4E, 0, 0, 0]
    Burl::UI::ImageHeader.dimensions(gif).should eq({30000_i64, 20000_i64})
  end

  it "answers nil for bytes that name no format, and for a cut-short header" do
    Burl::UI::ImageHeader.dimensions("not an image".to_slice).should be_nil
    Burl::UI::ImageHeader.dimensions(tc_png(7, 5)[0, 20]).should be_nil
    Burl::UI::ImageHeader.dimensions(Bytes[0xFF, 0xD8, 0xFF]).should be_nil
  end
end
