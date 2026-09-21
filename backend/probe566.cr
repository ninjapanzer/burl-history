require "./src/burl"

# #566 arm harness. Prints one `key\tvalue` line per observation.
def roots(path) : Hash(String, String)
  out = {} of String => String
  DB.open("sqlite3://#{path}") do |db|
    db.query("SELECT name, hash FROM merkle_roots ORDER BY name") do |rs|
      rs.each { out[rs.read(String)] = Burl::Merkle.hex(rs.read(Bytes)) }
    end
  end
  out
end

def pins(path) : Hash(String, String)
  out = {} of String => String
  DB.open("sqlite3://#{path}") do |db|
    db.query("SELECT copy_id, fork_root, consumed_root FROM published_copies") do |rs|
      rs.each do
        id = rs.read(String)
        out["pc.fork_root.#{id}"] = Burl::Merkle.hex(rs.read(Bytes))
        out["pc.consumed_root.#{id}"] = Burl::Merkle.hex?(rs.read(Bytes?)) || "(null)"
      end
    end
  end
  out
end

def emit(tag, h)
  h.each { |k, v| puts "#{tag}\t#{k}\t#{v}" }
end

case ARGV[0]
when "seed"
  home_path, copy_path = ARGV[1], ARGV[2]
  File.delete(home_path) if File.exists?(home_path)
  File.delete(copy_path) if File.exists?(copy_path)
  home = Burl::Database.create(home_path)
  notes = Burl::Notes.new(home.db)
  a = notes.create(nil, "Alpha", body: "one\ntwo")
  notes.create(nil, "Beta", body: "beta body")
  home.save
  copy_id = home.publish_copy_to(copy_path)
  home.save
  puts "copy_id\t#{copy_id}"
  home.close
  # Theirs edits its own copy, so the drain has something to carry.
  copy = Burl::Database.open(copy_path)
  cn = Burl::Notes.new(copy.db)
  target = cn.all.find { |n| n.title == "Alpha" }.not_nil!
  Burl::Blocks.new(copy.db).set_text(Burl::Blocks.new(copy.db).of(target.id).first.stable_id,
    "THEIRS EDITED THIS")
  copy.save
  copy.close
when "snap"
  emit("root", roots(ARGV[1]))
  emit("pin", pins(ARGV[1]))
when "gate3"
  # gate 3 read DIRECTLY: merkle_roots(fork:<id>) vs published_copies.fork_root
  db = Burl::Database.open(ARGV[1])
  db.db.query("SELECT copy_id, fork_root, consumed_root FROM published_copies") do |rs|
    rs.each do
      id = rs.read(String)
      fr = Burl::Merkle.hex(rs.read(Bytes))
      cr = Burl::Merkle.hex?(rs.read(Bytes?))
      base = cr || fr
      pin = db.merkle.root_hash_named("fork:#{id}")
      puts "gate3\tcopy_id=#{id}\tpin=#{pin || "(missing)"}\tbase=#{base}\tequal=#{pin == base}"
      present = db.db.query_one?("SELECT 1 FROM objects WHERE hash = ?",
        Burl::Merkle.bin(base), as: Int64)
      puts "gate5\tbase_object_present=#{!present.nil?}"
    end
  end
  db.close
when "drain"
  db = Burl::Database.open(ARGV[1])
  begin
    r = Burl::Import.apply!(db, ARGV[2])
    puts "drain\tOK\tnothing_to_do=#{r.nothing_to_do}\tconflicts=#{r.conflict_count}"
    puts "drain\ttitles=#{Burl::Notes.new(db.db).all.map(&.title).sort.join("|")}"
    texts = [] of String
    Burl::Notes.new(db.db).all.each do |n|
      Burl::Blocks.new(db.db).of(n.id).each { |b| texts << b.text }
    end
    puts "drain\ttheirs_edit_present=#{texts.includes?("THEIRS EDITED THIS")}"
  rescue e
    puts "drain\tRAISED\t#{e.class}"
    puts "drain\tmessage\t#{e.message}"
  end
  db.close
end

# appended: publish a SECOND copy and give it an edit, so a fixture that
# already carries a `history` root (left by a completed drain) still has
# something to drain in the arms.
if ARGV[0] == "publish2"
  home = Burl::Database.open(ARGV[1])
  cid = home.publish_copy_to(ARGV[2])
  home.save
  puts "copy_id\t#{cid}"
  home.close
  copy = Burl::Database.open(ARGV[2])
  cn = Burl::Notes.new(copy.db)
  t = cn.all.find { |x| x.title == "Beta" }.not_nil!
  Burl::Blocks.new(copy.db).set_text(Burl::Blocks.new(copy.db).of(t.id).first.stable_id,
    "THEIRS EDITED BETA")
  copy.save
  copy.close
end

if ARGV[0] == "kinds"
  DB.open("sqlite3://#{ARGV[1]}") do |db|
    db.query("SELECT kind, count(*) FROM merkle_roots GROUP BY kind ORDER BY kind") do |rs|
      rs.each { puts "kind\t#{rs.read(String)}\t#{rs.read(Int64)}" }
    end
  end
end
