require "./picture_caps"

module Burl
  module UI
    # The size an image's own header declares, read without decoding it.
    #
    # `LoadImageFromMemory` allocates the whole decoded image before it
    # returns, and a small file can declare a very large one (a 200 KB PNG of
    # one colour can declare 30000 by 30000, which is 3.6 GB of pixels). The
    # binding has no header-only probe, so this reads the few header bytes
    # the four formats `PictureCaps.format` names put the size in, and
    # `TextureCache` refuses on it before the decoder is asked.
    #
    # Pure, with no raylib in it. nil means the size could not be read here:
    # the bytes name no format of the four, or the header is cut short. The
    # caller treats a cut-short header of a *named* format as undecodable,
    # since the decoder would refuse it too, and an unnamed format as
    # unprobed (raylib also decodes TGA, PSD and others, which this does not
    # read).
    module ImageHeader
      # Width and height as the header declares them, or nil.
      def self.dimensions(bytes : Bytes) : {Int64, Int64}?
        case PictureCaps.format(bytes)
        in Nil                       then nil
        in PictureCaps::Format::Png  then png(bytes)
        in PictureCaps::Format::Jpeg then jpeg(bytes)
        in PictureCaps::Format::Bmp  then bmp(bytes)
        in PictureCaps::Format::Gif  then gif(bytes)
        end
      end

      # IHDR is always the first chunk: 8 signature bytes, a 4-byte length,
      # "IHDR", then width and height as big-endian 32-bit integers.
      private def self.png(b : Bytes) : {Int64, Int64}?
        return unless b.size >= 24 && String.new(b[12, 4]) == "IHDR"
        {be32(b, 16), be32(b, 20)}
      end

      # The first start-of-frame marker (SOF0-SOF15, bar the three that are
      # not frames: DHT C4, JPG C8, DAC CC) carries height then width.
      private def self.jpeg(b : Bytes) : {Int64, Int64}?
        i = 2
        while i + 4 <= b.size
          return unless b[i] == 0xFF
          marker = b[i + 1]
          if marker == 0xFF
            i += 1
          elsif marker == 0x01 || (0xD0 <= marker <= 0xD9)
            i += 2
          else
            len = (b[i + 2].to_i << 8) | b[i + 3]
            if 0xC0 <= marker <= 0xCF && marker != 0xC4 && marker != 0xC8 && marker != 0xCC
              return unless i + 9 <= b.size
              return {((b[i + 7].to_i64 << 8) | b[i + 8]), ((b[i + 5].to_i64 << 8) | b[i + 6])}
            end
            return if len < 2
            i += 2 + len
          end
        end
        nil
      end

      # BITMAPCOREHEADER (12 bytes) has 16-bit sizes; every later header has
      # signed 32-bit ones, where a negative height means top-down.
      private def self.bmp(b : Bytes) : {Int64, Int64}?
        return unless b.size >= 26
        if le32(b, 14) == 12
          {le16(b, 18), le16(b, 20)}
        else
          return unless b.size >= 26
          w = le32(b, 18).to_i32!.to_i64
          h = le32(b, 22).to_i32!.to_i64
          {w.abs, h.abs}
        end
      end

      private def self.gif(b : Bytes) : {Int64, Int64}?
        return unless b.size >= 10
        {le16(b, 6), le16(b, 8)}
      end

      private def self.be32(b : Bytes, at : Int32) : Int64
        (b[at].to_i64 << 24) | (b[at + 1].to_i64 << 16) | (b[at + 2].to_i64 << 8) | b[at + 3].to_i64
      end

      private def self.le32(b : Bytes, at : Int32) : Int64
        b[at].to_i64 | (b[at + 1].to_i64 << 8) | (b[at + 2].to_i64 << 16) | (b[at + 3].to_i64 << 24)
      end

      private def self.le16(b : Bytes, at : Int32) : Int64
        b[at].to_i64 | (b[at + 1].to_i64 << 8)
      end
    end
  end
end
