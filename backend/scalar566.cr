require "./src/burl"

def counts(db) : String
  t = db.db.scalar("SELECT count(*) FROM merge_conflicts").as(Int64)
  o = db.db.scalar("SELECT count(*) FROM merge_conflicts WHERE resolved_at IS NULL").as(Int64)
  s = db.db.scalar("SELECT count(*) FROM merge_conflicts WHERE note_stable_id = block_stable_id").as(Int64)
  "rows=#{t} unresolved=#{o} scalar_rows=#{s}"
end

def sides(db) : Nil
  db.db.query("SELECT id, note_stable_id, block_stable_id, base_hash, mine_hash, theirs_hash " \
              "FROM merge_conflicts WHERE resolved_at IS NULL") do |rs|
    rs.each do
      id = rs.read(Int64); nsid = rs.read(String); bsid = rs.read(String)
      puts "row\tid=#{id}\tscalar=#{nsid == bsid}"
      {"base" => rs.read(Bytes?), "mine" => rs.read(Bytes?), "theirs" => rs.read(Bytes?)}.each do |nm, h|
        if h.nil?
          puts "side\t#{nm}\tnull"
          next
        end
        hex = Burl::Merkle.hex(h)
        row = db.db.query_one?("SELECT kind, substr(body,1,15) FROM objects WHERE hash = ?", h,
          as: {String, String})
        if row
          puts "side\t#{nm}\tpresent\tkind=#{row[0]}\ttag=#{row[1]}"
        else
          puts "side\t#{nm}\tGONE"
        end
      end
      # Has a SUPERSEDING object been written beside it for the same note?
      versions = db.merkle.note_object_hashes(nsid)
      tags = versions.map do |v|
        db.db.query_one?("SELECT substr(body,1,15) FROM objects WHERE hash = ?",
          Burl::Merkle.bin(v), as: String) || "?"
      end
      puts "versions\tnote=#{nsid}\tcount=#{versions.size}\ttags=#{tags.uniq.join(",")}"
    end
  end
end

case ARGV[0]
when "seed"
  home_path, copy_path = ARGV[1], ARGV[2]
  [home_path, copy_path].each { |p| File.delete(p) if File.exists?(p) }
  home = Burl::Database.create(home_path)
  n = Burl::Notes.new(home.db)
  a = n.create(nil, "Alpha", body: "body stays put")
  home.save
  cid = home.publish_copy_to(copy_path)
  home.save
  # A SCALAR collision: both sides rename the same note differently.
  n.rename(a.id, "MINE title")
  home.save
  home.close
  copy = Burl::Database.open(copy_path)
  cn = Burl::Notes.new(copy.db)
  t = cn.all.find { |x| x.title == "Alpha" }.not_nil!
  cn.rename(t.id, "THEIRS title")
  copy.save
  copy.close
  puts "copy_id\t#{cid}"
when "drain"
  db = Burl::Database.open(ARGV[1])
  begin
    r = Burl::Import.apply!(db, ARGV[2])
    puts "drain\tOK\tconflicts=#{r.conflict_count}"
  rescue e
    puts "drain\tRAISED\t#{e.class}\t#{e.message}"
  end
  puts "counts\t#{counts(db)}"
  db.close
when "count"
  db = Burl::Database.open(ARGV[1])
  puts "counts\t#{counts(db)}"
  sides(db)
  db.close
when "theirs"
  db = Burl::Database.open(ARGV[1])
  id = db.db.scalar("SELECT id FROM merge_conflicts WHERE resolved_at IS NULL ORDER BY id LIMIT 1").as(Int64?)
  if id.nil?
    puts "theirs\tNO UNRESOLVED ROW -- arm measured nothing"
  else
    begin
      Burl::Conflicts.resolve!(db, id, (ARGV[2]? == "mine" ? Burl::Conflicts::Resolution::Mine : Burl::Conflicts::Resolution::Theirs))
      puts "theirs\tOK\tid=#{id}"
      puts "theirs\ttitles=#{Burl::Notes.new(db.db).all.map(&.title).sort.join("|")}"
    rescue e
      puts "theirs\tRAISED\t#{e.class}\t#{e.message}"
    end
  end
  puts "counts\t#{counts(db)}"
  db.close
end
