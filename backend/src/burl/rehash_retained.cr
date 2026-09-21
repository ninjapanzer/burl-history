# #566 PROTOTYPE -- NOT FOR MERGE.
#
# Rehashes RETAINED roots (every row of `merkle_roots`, kind-blind) out
# of `burl-note-v5` and `burl-note-v6` into the current NOTE_TAG, and
# no-FK root pins plus `merge_conflicts`' three object pins in the same
# transaction.
#
# The retired-tag reader below is MIGRATION-SCOPED by construction: it
# is reached only from `Migrate.run` and is deleted with the tag it
# reads.
module Burl
  module RehashRetained
    extend self

    class R
      def initialize(text : String)
        @b = text.to_slice
        @p = 0
      end

      def net : String
        len = 0
        loop do
          c = take
          break if c === ':'
          len = len * 10 + (c - '0'.ord)
        end
        v = String.new(@b[@p, len])
        @p += len
        take
        v
      end

      def opt : String?
        case take
        when '+'.ord then net
        when '-'.ord then nil
        else              raise Merkle::Error.new("bad opt marker")
        end
      end

      def done? : Bool
        @p == @b.size
      end

      private def take : Int32
        c = @b[@p].to_i
        @p += 1
        c
      end
    end

    def body_of(conn, hash : String)
      conn.query_one?("SELECT body FROM objects WHERE hash = ?", Merkle.bin(hash), as: String)
    end

    def edges_of(conn, hash : String) : Array(String)
      conn.query_all("SELECT child_hash FROM object_edges WHERE parent_hash = ? ORDER BY seq",
        Merkle.bin(hash), as: Bytes).map { |b| Merkle.hex(b) }
    end

    def store(conn, blob) : String
      conn.exec("INSERT OR IGNORE INTO objects (hash, kind, size, body) VALUES (?,?,?,?)",
        Merkle.bin(blob.hash), blob.kind, blob.text.bytesize, blob.text)
      blob.children.each_with_index do |child, i|
        conn.exec("INSERT OR IGNORE INTO object_edges (parent_hash, seq, child_hash) VALUES (?,?,?)",
          Merkle.bin(blob.hash), i, Merkle.bin(child))
      end
      blob.hash
    end

    def rehash_note(conn, hash : String, seen : Hash(String, String)) : String
      if got = seen[hash]?
        return got
      end
      body = body_of(conn, hash) || raise Merkle::Error.new("no object #{hash}")
      tag = R.new(body).net
      if tag == Merkle::NOTE_TAG
        seen[hash] = hash
        return hash
      end
      unless tag == "burl-note-v6" || tag == "burl-note-v5"
        raise Merkle::Error.new("no reader for #{tag}")
      end
      r = R.new(body)
      r.net
      sid = r.net; parent = r.opt; sort_key = r.net; title = r.net; format = r.net
      ext = r.opt; icon = r.opt; spans = r.opt
      # `archived` joined the body at v6 (#538); a v5 body has no such
      # field and reads back false, which is exact about the bytes
      # rather than a default.
      archived = tag == "burl-note-v6" ? r.net == "1" : false
      files = Array(Merkle::FileEntry).new
      r.net.to_i.times { files << Merkle::FileEntry.new(r.net, r.opt, r.net) }
      linked = Array(Merkle::LinkedEntry).new
      r.net.to_i.times { linked << Merkle::LinkedEntry.new(r.net, r.net, r.opt) }
      shortcuts = Array(Merkle::ShortcutEntry).new
      r.net.to_i.times { shortcuts << Merkle::ShortcutEntry.new(r.net) }
      bc = r.net.to_i
      cc = r.net.to_i
      edges = edges_of(conn, hash)
      blocks = edges[0, bc]
      kids = edges[bc, cc].map { |c| rehash_note(conn, c, seen) }
      row = Merkle::Row.new(id: 0_i64, parent_id: nil, stable_id: sid, sort_key: sort_key,
        title: title, format: format, extension: ext, icon: icon, rich_spans: spans,
        archived: archived)
      text = Merkle.serialize_note(row, parent, blocks.size, kids.size,
        Merkle::Attached.new(files, linked, shortcuts), false)
      out = store(conn, Merkle::Blob.of("note", text, blocks + kids))
      seen[hash] = out
      out
    end

    def rehash_root(conn, hash : String, seen : Hash(String, String)) : String
      body = body_of(conn, hash) || raise Merkle::Error.new("no root object #{hash}")
      root = Merkle.parse_root_object(body, edges_of(conn, hash))
      kids = root.children.map { |c| rehash_note(conn, c, seen) }
      text = Merkle.serialize_root(kids.size, !root.settings.nil?)
      edges = root.settings ? [root.settings.not_nil!] + kids : kids
      store(conn, Merkle::Blob.of("root", text, edges))
    end

    # Kind-blind: one pass over every row of `merkle_roots`.
    def run!(conn) : Bool
      seen = {} of String => String
      moved = {} of String => String
      rows = conn.query_all("SELECT name, hash FROM merkle_roots ORDER BY name",
        as: {String, Bytes}).map { |(n, h)| {n, Merkle.hex(h)} }
      rows.each do |(name, old)|
        fresh = rehash_root(conn, old, seen)
        next if fresh == old
        moved[old] = fresh
        conn.exec("UPDATE merkle_roots SET hash = ? WHERE name = ?", Merkle.bin(fresh), name)
      end
      return false if moved.empty?
      {"published_copies" => %w[fork_root consumed_root],
       "imports"          => %w[fork_root theirs_root pre_import_root merged_root]}.each do |table, cols|
        cols.each do |col|
          moved.each do |old, fresh|
            conn.exec("UPDATE #{table} SET #{col} = ? WHERE #{col} = ?",
              Merkle.bin(fresh), Merkle.bin(old))
          end
        end
      end
      %w[base_hash mine_hash theirs_hash].each do |col|
        seen.each do |old, fresh|
          next if old == fresh
          conn.exec("UPDATE merge_conflicts SET #{col} = ? WHERE #{col} = ?",
            Merkle.bin(fresh), Merkle.bin(old))
        end
      end
      true
    end
  end
end
