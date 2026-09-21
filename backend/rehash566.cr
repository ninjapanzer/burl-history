require "./src/burl"

# #566 first-slice PROTOTYPE. Not for merge.
#
# Rehashes RETAINED roots (all four kinds: live, pin, history,
# checkpoint) from `burl-note-v6` into the current NOTE_TAG, so that no
# object in a retired tag survives a bump.
#
# It needs a reader for the retired tag, which #542's rule 4 removed.
# That reader is PRIVATE TO THIS PROTOTYPE, is not exported, and is not
# added to `accepted_tags` -- it is the stated precondition of the
# measurement, not a proposal.
module Rehash566
  extend self

  # A minimal netstring reader. Deliberately its own rather than
  # `Merkle::Reader`, which is private: reaching into a private class
  # would make the prototype depend on an implementation detail it is
  # not testing.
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
      else              raise "bad opt marker"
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

  record V6Note,
    stable_id : String, parent : String?, sort_key : String, title : String,
    format : String, extension : String?, icon : String?, rich_spans : String?,
    archived : Bool, attached : Burl::Merkle::Attached,
    blocks : Array(String), children : Array(String)

  # `burl-note-v6` = today's body minus the guidance marker. Positional
  # off the tag for `.parse_note`'s reason.
  def parse_v6(text : String, edges : Array(String)) : V6Note
    r = R.new(text)
    tag = r.net
    raise "expected burl-note-v6, got #{tag.inspect}" unless tag == "burl-note-v6"
    sid = r.net
    parent = r.opt
    sort_key = r.net
    title = r.net
    format = r.net
    ext = r.opt
    icon = r.opt
    spans = r.opt
    archived = r.net == "1"
    files = Array(Burl::Merkle::FileEntry).new
    r.net.to_i.times { files << Burl::Merkle::FileEntry.new(r.net, r.opt, r.net) }
    linked = Array(Burl::Merkle::LinkedEntry).new
    r.net.to_i.times { linked << Burl::Merkle::LinkedEntry.new(r.net, r.net, r.opt) }
    shortcuts = Array(Burl::Merkle::ShortcutEntry).new
    r.net.to_i.times { shortcuts << Burl::Merkle::ShortcutEntry.new(r.net) }
    bc = r.net.to_i
    cc = r.net.to_i
    raise "v6 body has trailing bytes" unless r.done?
    raise "v6 edges #{edges.size} != #{bc}+#{cc}" unless edges.size == bc + cc
    V6Note.new(sid, parent, sort_key, title, format, ext, icon, spans, archived,
      Burl::Merkle::Attached.new(files, linked, shortcuts),
      edges[0, bc], edges[bc, cc])
  end

  def body_of(conn, hash : String) : {String, String}?
    conn.query_one?("SELECT kind, body FROM objects WHERE hash = ?",
      Burl::Merkle.bin(hash), as: {String, String})
  end

  def edges_of(conn, hash : String) : Array(String)
    conn.query_all("SELECT child_hash FROM object_edges WHERE parent_hash = ? ORDER BY seq",
      Burl::Merkle.bin(hash), as: Bytes).map { |b| Burl::Merkle.hex(b) }
  end

  def store(conn, blob) : String
    conn.exec("INSERT OR IGNORE INTO objects (hash, kind, size, body) VALUES (?,?,?,?)",
      Burl::Merkle.bin(blob.hash), blob.kind, blob.text.bytesize, blob.text)
    blob.children.each_with_index do |child, i|
      conn.exec("INSERT OR IGNORE INTO object_edges (parent_hash, seq, child_hash) VALUES (?,?,?)",
        Burl::Merkle.bin(blob.hash), i, Burl::Merkle.bin(child))
    end
    blob.hash
  end

  # Returns the note's hash under the CURRENT tag. Already-current
  # objects are returned unchanged, which is what makes this idempotent
  # and what makes a second run a no-op rather than a second layer.
  def rehash_note(conn, hash : String, seen : Hash(String, String)) : String
    if got = seen[hash]?
      return got
    end
    kind, body = body_of(conn, hash) || raise "no object #{hash}"
    tag = R.new(body).net
    if tag == Burl::Merkle::NOTE_TAG
      seen[hash] = hash
      return hash
    end
    n = parse_v6(body, edges_of(conn, hash))
    blocks = n.blocks # BLOCK_TAG did not move, so a block never rehashes
    kids = n.children.map { |c| rehash_note(conn, c, seen) }
    row = Burl::Merkle::Row.new(id: 0_i64, parent_id: nil, stable_id: n.stable_id,
      sort_key: n.sort_key, title: n.title, format: n.format,
      extension: n.extension, icon: n.icon, rich_spans: n.rich_spans,
      archived: n.archived)
    text = Burl::Merkle.serialize_note(row, n.parent, blocks.size, kids.size, n.attached, false)
    out = store(conn, Burl::Merkle::Blob.of("note", text, blocks + kids))
    seen[hash] = out
    out
  end

  def rehash_root(conn, hash : String, seen : Hash(String, String)) : String
    _, body = body_of(conn, hash) || raise "no root object #{hash}"
    root = Burl::Merkle.parse_root_object(body, edges_of(conn, hash))
    kids = root.children.map { |c| rehash_note(conn, c, seen) }
    text = Burl::Merkle.serialize_root(kids.size, !root.settings.nil?)
    edges = root.settings ? [root.settings.not_nil!] + kids : kids
    store(conn, Burl::Merkle::Blob.of("root", text, edges))
  end

  # mode: "p1" roots only; "p2" roots plus the six no-FK pins.
  def run(path : String, mode : String)
    db = Burl::Database.open(path)
    db.db.using_connection do |conn|
      conn.exec "BEGIN IMMEDIATE"
      begin
        seen = {} of String => String
        moved = {} of String => String
        rows = conn.query_all("SELECT name, hash FROM merkle_roots ORDER BY name",
          as: {String, Bytes}).map { |(n, h)| {n, Burl::Merkle.hex(h)} }
        rows.each do |(name, old)|
          fresh = rehash_root(conn, old, seen)
          moved[old] = fresh
          next if fresh == old
          conn.exec("UPDATE merkle_roots SET hash = ? WHERE name = ?", Burl::Merkle.bin(fresh), name)
          STDERR.puts "root\t#{name}\t#{old[0, 12]}\t#{fresh[0, 12]}"
        end
        if mode == "p2" || mode == "p3"
          # The six columns with no FK to objects(hash). They are
          # invisible to a rehash that works through the object graph,
          # which is exactly why they need naming here.
          {"published_copies" => %w[fork_root consumed_root],
           "imports"          => %w[fork_root theirs_root pre_import_root merged_root]}.each do |table, cols|
            cols.each do |col|
              moved.each do |old, fresh|
                next if old == fresh
                conn.exec("UPDATE #{table} SET #{col} = ? WHERE #{col} = ?",
                  Burl::Merkle.bin(fresh), Burl::Merkle.bin(old))
              end
            end
          end
        end
        if mode == "p3"

          # P3: also remap merge_conflicts three sides through the note map.

          %w[base_hash mine_hash theirs_hash].each do |col|

            seen.each do |old, fresh|

              next if old == fresh

              conn.exec("UPDATE merge_conflicts SET #{col} = ? WHERE #{col} = ?",

                Burl::Merkle.bin(fresh), Burl::Merkle.bin(old))

            end

          end

        end

        conn.exec "COMMIT"
      rescue e
        conn.exec "ROLLBACK"
        raise e
      end
    end
    db.save
    db.close
  end
end

Rehash566.run(ARGV[0], ARGV[1])
