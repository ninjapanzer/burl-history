require "./src/burl"
db = Burl::Database.open(ARGV[0])
names = [] of String
db.db.query("SELECT name FROM merkle_roots WHERE kind IN ('checkpoint','history') ORDER BY name") do |rs|
  rs.each { names << rs.read(String) }
end
puts "targets\t#{names.size}\t#{names.first?}"
if n = names.first?
  begin
    kept = db.revert_to!(n)
    puts "revert\tOK\tkept=#{kept}"
    puts "revert\ttitles=#{Burl::Notes.new(db.db).all.map(&.title).sort.join("|")}"
  rescue e
    puts "revert\tRAISED\t#{e.class}\t#{e.message}"
  end
end
db.close
