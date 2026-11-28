require "./spec_helper"

# The diff sync's exchange, home to phone (plan 247 slice B, note 1930).
# Helpers are prefixed `sx_`, since every backend spec shares one binary.

private SX_PEER = "SHA256:phone"

# A home with Work > Handoffs > Log and Work > Plans, edited and saved a
# few times so it names several checkpoints, and a phone fork of Work.
private def sx_home(&)
  with_test_db do |home|
    notes = Burl::Notes.new(home.db)
    work = notes.create(nil, "Work", body: "w1")
    handoffs = notes.create(work.id, "Handoffs", body: "h1")
    log = notes.create(handoffs.id, "Log", body: (1..40).map { |i| "line #{i}" }.join('\n'))
    notes.create(work.id, "Plans", body: "p1")
    notes.create(nil, "Elsewhere", body: "not forked")
    home.save
    notes.append_body(log.id, "line 41")
    home.save
    notes.set_body(handoffs.id, "h1\nh2")
    home.save
    with_scratch_path do |phone_path|
      result = Burl::Fork.write!(home, work.id, phone_path)
      phone = Burl::Database.open(phone_path)
      begin
        yield home, phone, work, log, result.root
      ensure
        phone.close
      end
    end
  end
end

# Every object `hash` reaches in `db`, through `edges_of`.
private def sx_closure(db : Burl::Database, hash : String, seen = Set(String).new) : Set(String)
  return seen unless seen.add?(hash)
  db.merkle.edges_of(hash).each { |child| sx_closure(db, child, seen) }
  seen
end

private def sx_sync!(home : Burl::Database, phone : Burl::Database, work : Burl::Note,
                     fork_root : String, sync_id : String) : Burl::SyncExchange::Payload
  payload = Burl::SyncExchange.down(home, SX_PEER, work.stable_id, held_roots: [fork_root])
  Burl::SyncExchange.apply!(phone, payload)
  Burl::SyncExchange.record!(home, SX_PEER, work.stable_id, sync_id, payload.versions.map(&.name))
  payload
end

describe Burl::SyncExchange do
  # Predicted: after the first sync the phone holds every version of Work
  # home names, with its whole closure, under a root of home's name; and
  # it holds nothing of the note home did not fork.
  it "carries every version of the scope note home holds on the first sync" do
    sx_home do |home, phone, work, _, fork_root|
      versions = Burl::SyncExchange.versions(home, work.stable_id)
      # The fixture fired: three saves name at least three checkpoints.
      versions.size.should be >= 3
      sx_sync!(home, phone, work, fork_root, "s1")
      versions.each do |v|
        phone.merkle.root_hash_named(v.name).should_not be_nil
        sx_closure(home, v.note).each { |h| phone.merkle.object_kind(h).should_not be_nil }
      end
      phone.db.scalar("SELECT count(*) FROM objects WHERE kind = 'note' AND instr(body, 'Elsewhere') > 0").as(Int64).should eq(0)
      # Every version of the deepest note home can restore, the phone can too.
      log = home.db.query_one("SELECT stable_id FROM notes WHERE title = 'Log'", as: String)
      home_versions = versions.flat_map { |v| sx_closure(home, v.note).to_a }.to_set &
                      home.merkle.note_object_hashes(log).to_set
      home_versions.size.should be >= 2
      (home_versions - phone.merkle.note_object_hashes(log).to_set).should be_empty
    end
  end

  # Predicted: with nothing new at home, a second sync sends nothing, and
  # the phone's file does not change.
  it "sends nothing when nothing changed" do
    sx_home do |home, phone, work, _, fork_root|
      sx_sync!(home, phone, work, fork_root, "s1")
      objects = phone.db.scalar("SELECT count(*) FROM objects").as(Int64)
      roots = phone.db.scalar("SELECT count(*) FROM merkle_roots").as(Int64)
      3.times do |i|
        payload = sx_sync!(home, phone, work, fork_root, "s#{i + 2}")
        payload.versions.should be_empty
        payload.objects.should be_empty
      end
      phone.db.scalar("SELECT count(*) FROM objects").as(Int64).should eq(objects)
      phone.db.scalar("SELECT count(*) FROM merkle_roots").as(Int64).should eq(roots)
    end
  end

  # Predicted: an edit at home after a sync travels as the new versions
  # only, and the long note's new list travels as a delta, much shorter
  # than the list.
  it "sends only what changed since, with a long list as a delta" do
    sx_home do |home, phone, work, log, fork_root|
      sx_sync!(home, phone, work, fork_root, "s1")
      Burl::Notes.new(home.db).append_body(log.id, "line 42")
      home.save
      payload = sx_sync!(home, phone, work, fork_root, "s2")
      payload.versions.size.should eq(1)
      log_object = payload.objects.find! { |o| o.kind == "note" && o.body.includes?("Log") }
      log_object.base.should_not be_nil
      full = home.merkle.edges_of(log_object.hash)
      # 42 lines, plus whatever else the note lists (its child notes, guidance).
      full.size.should be >= 42
      log_object.list.size.should be < 5
      phone.merkle.edges_of(log_object.hash).should eq(full)
    end
  end

  # Predicted: a root the phone has thinned since a sync is not sent back
  # to it, because home recorded the phone holding it.
  it "never sends back a root the phone has thinned" do
    sx_home do |home, phone, work, _, fork_root|
      first = sx_sync!(home, phone, work, fork_root, "s1")
      thinned = first.versions.first.name
      phone.db.exec "DELETE FROM merkle_roots WHERE name = ?", thinned
      payload = sx_sync!(home, phone, work, fork_root, "s2")
      payload.versions.map(&.name).should_not contain(thinned)
      phone.merkle.root_hash_named(thinned).should be_nil
    end
  end

  # Predicted: an object whose hash does not match what it came with
  # stops the whole payload, and nothing of it lands.
  it "lands a payload whole or not at all" do
    sx_home do |home, phone, work, _, fork_root|
      payload = Burl::SyncExchange.down(home, SX_PEER, work.stable_id, held_roots: [fork_root])
      objects = payload.objects.dup
      # Any object will do; a history that only rewords notes sends no new block.
      objects.empty?.should be_false
      i = 0
      bad = objects[i]
      objects[i] = Burl::SyncExchange::WireObject.new(bad.hash, bad.kind, bad.body + "x", bad.list, bad.base)
      before = phone.db.scalar("SELECT count(*) FROM objects").as(Int64)
      expect_raises(Burl::Merkle::Error, /hashes to/) do
        Burl::SyncExchange.apply!(phone, Burl::SyncExchange::Payload.new(payload.versions, objects))
      end
      phone.db.scalar("SELECT count(*) FROM objects").as(Int64).should eq(before)
      phone.db.scalar("SELECT count(*) FROM merkle_roots WHERE reason = 'synced'").as(Int64).should eq(0)
    end
  end

  # Predicted: any list survives encode-then-expand against any base.
  it "round-trips a list delta through inserts, deletes and moves" do
    random = Random.new(247)
    hashes = (0...60).map { |i| Digest::SHA256.hexdigest("h#{i}") }
    with_test_db do |db|
      200.times do
        base = hashes.sample(random.rand(0..30), random)
        children = (base.select { random.rand < 0.8 } + hashes.sample(random.rand(0..5), random)).uniq.shuffle(random)
        children = children.sort_by { |h| base.index(h) || 100 } if random.rand < 0.5
        encoded = Burl::SyncExchange.encode(base, children)
        expanded = [] of String
        encoded.each do |entry|
          if entry.starts_with?('=')
            start, count = entry[1..].split(':').map(&.to_i)
            expanded.concat(base[start, count])
          else
            expanded << entry
          end
        end
        expanded.should eq(children)
      end
      db.should_not be_nil
    end
  end
end
