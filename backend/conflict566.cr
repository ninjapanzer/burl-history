require "./src/burl"

# Arm 3: an UNRESOLVED merge_conflicts row across a bump.
def counts(db) : String
  total = db.db.scalar("SELECT count(*) FROM merge_conflicts").as(Int64)
  open = db.db.scalar("SELECT count(*) FROM merge_conflicts WHERE resolved_at IS NULL").as(Int64)
  "rows=#{total} unresolved=#{open}"
end

def sides_resolvable(db) : String
  acc = [] of String
  db.db.query("SELECT id, base_hash, mine_hash, theirs_hash FROM merge_conflicts WHERE resolved_at IS NULL") do |rs|
    rs.each do
      id = rs.read(Int64)
      %w[base mine theirs].each_with_index do |name, i|
        h = rs.read(Bytes?)
        next acc << "#{id}.#{name}=null" if h.nil?
        present = db.db.query_one?("SELECT 1 FROM objects WHERE hash = ?", h, as: Int64)
        acc << "#{id}.#{name}=#{present.nil? ? "GONE" : "present"}"
      end
    end
  end
  acc.join(" ")
end

case ARGV[0]
when "seed"
  home_path, copy_path = ARGV[1], ARGV[2]
  [home_path, copy_path].each { |p| File.delete(p) if File.exists?(p) }
  home = Burl::Database.create(home_path)
  n = Burl::Notes.new(home.db)
  a = n.create(nil, "Alpha", body: "shared line")
  home.save
  cid = home.publish_copy_to(copy_path)
  home.save
  sid = Burl::Blocks.new(home.db).of(a.id).first.stable_id
  # Both sides edit the SAME line -> a real conflict on the drain.
  Burl::Blocks.new(home.db).set_text(sid, "MINE rewrote it")
  home.save
  home.close
  copy = Burl::Database.open(copy_path)
  Burl::Blocks.new(copy.db).set_text(sid, "THEIRS rewrote it")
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
  puts "sides\t#{sides_resolvable(db)}"
  db.close
when "theirs"
  db = Burl::Database.open(ARGV[1])
  id = db.db.scalar("SELECT id FROM merge_conflicts WHERE resolved_at IS NULL ORDER BY id LIMIT 1").as(Int64?)
  if id.nil?
    puts "theirs\tNO UNRESOLVED ROW -- arm measured nothing"
  else
    begin
      Burl::Conflicts.resolve!(db, id, Burl::Conflicts::Resolution::Theirs)
      puts "theirs\tOK\tid=#{id}"
      texts = [] of String
      Burl::Notes.new(db.db).all.each { |n| Burl::Blocks.new(db.db).of(n.id).each { |b| texts << b.text } }
      puts "theirs\ttext=#{texts.join("|")}"
    rescue e
      puts "theirs\tRAISED\t#{e.class}\t#{e.message}"
    end
  end
  puts "counts\t#{counts(db)}"
  db.close
end
