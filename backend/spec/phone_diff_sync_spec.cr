require "./spec_helper"
require "../src/burl/phone_engine"

# The diff sync over HTTP (plan 247 slice B, design note 1930): a phone's
# sync goes through home's `/sync`, keeps its file, brings home's history of
# the note, and tells home what it holds; an older home without the route
# gets today's whole-fork pull. Helpers are prefixed `pds_`, since every
# backend spec shares one binary. Home is a real Serve host on loopback.

private def pds_env(&)
  saved = {"HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME", "XDG_STATE_HOME", "XDG_DATA_HOME",
           Burl::Attribution::HOST_ENV_VAR}.map { |v| {v, ENV[v]?} }
  previous_process = Burl::Attribution.process
  with_scratch_path(".app") do |app|
    begin
      Burl::PhoneEngine.home!(app)
      yield app
    ensure
      saved.each { |(var, value)| value ? (ENV[var] = value) : ENV.delete(var) }
      Burl::Attribution.process = previous_process
    end
  end
end

private def pds_home(sync : Bool = true, &)
  with_test_db do |home|
    notes = Burl::Notes.new(home.db)
    active = notes.create(nil, "Active", body: "one")
    notes.create(active.id, "Child", body: "two")
    notes.create(nil, "Outside", body: "Not on the phone.")
    home.save
    gate = Burl::Serve::Gate.new
    with_scratch_path(".spool") do |spool|
      Dir.mkdir_p(spool)
      host = Burl::Serve::Host.new(home, gate, spool: spool, log: nil, host_key: Burl::Serve::HostKey.generate,
        receive_enabled: true, forks_enabled: true)
      host.sync_enabled = sync
      host.bind("127.0.0.1", 0)
      spawn { host.listen }
      Fiber.yield
      begin
        yield home, host, gate, active
      ensure
        host.close
      end
    end
  end
end

private def pds_synced_roots(db : Burl::Database) : Int64
  db.db.scalar("SELECT count(*) FROM merkle_roots WHERE reason = 'synced'").as(Int64)
end

describe "Burl::PhoneEngine syncing through /sync (plan 247, slice B)" do
  # Predicted: after home edits, a sync pulls through /sync. The phone's
  # live note reads home's text, it holds every checkpoint home names for
  # the note, home records the phone holding them (confirmed, nothing
  # pending), and a later edit brings only the newer versions.
  it "keeps the file, brings home's history, and home records what the phone holds" do
    pds_env do |app|
      pds_home do |home, host, gate, active|
        path = File.join(app, "phone.burl")
        Burl::PhoneEngine.pull_first(host.base_url, gate.code, active.stable_id, path)
        engine = Burl::PhoneEngine.open(path, "SM-S921U", app)
        begin
          Burl::Notes.new(home.db).set_body(active.id, "one\nchanged at home")
          home.save
          synced = engine.sync(host.base_url, gate.code, active.stable_id)
          synced.forked.should_not be_nil
          engine.db.db.query_one("SELECT body FROM notes WHERE stable_id = ?", active.stable_id, as: String).should eq("one\nchanged at home")

          versions = Burl::SyncExchange.versions(home, active.stable_id)
          # The fixture fired: home names checkpoints for the note.
          versions.size.should be >= 2
          versions.each { |v| engine.db.merkle.root_hash_named(v.name).should_not be_nil }
          pds_synced_roots(engine.db).should eq(versions.size)

          holder = home.db.query_one("SELECT peer FROM sync_peers WHERE scope = ?", active.stable_id, as: String)
          Burl::SyncExchange.recorded_roots(home, holder, active.stable_id).should eq(versions.map(&.name).to_set)
          home.db.scalar("SELECT count(*) FROM sync_peers WHERE scope LIKE 'pending:%'").as(Int64).should eq(0)

          Burl::Notes.new(home.db).set_body(active.id, "one\nchanged again")
          home.save
          engine.sync(host.base_url, gate.code, active.stable_id)
          newer = Burl::SyncExchange.versions(home, active.stable_id)
          newer.size.should be > versions.size
          pds_synced_roots(engine.db).should eq(newer.size)
          engine.db.db.query_one("SELECT body FROM notes WHERE stable_id = ?", active.stable_id, as: String).should eq("one\nchanged again")
        ensure
          engine.close
        end
      end
    end
  end

  # Predicted: a home that answers /sync with 404, as an older build does,
  # gets today's whole-fork pull, with the same result on the phone, and
  # neither side records a sync.
  it "falls back to the whole fork for a home without /sync" do
    pds_env do |app|
      pds_home(sync: false) do |home, host, gate, active|
        path = File.join(app, "phone.burl")
        Burl::PhoneEngine.pull_first(host.base_url, gate.code, active.stable_id, path)
        engine = Burl::PhoneEngine.open(path, "SM-S921U", app)
        begin
          Burl::Notes.new(home.db).set_body(active.id, "one\nchanged at home")
          home.save
          synced = engine.sync(host.base_url, gate.code, active.stable_id)
          synced.forked.should_not be_nil
          engine.db.db.query_one("SELECT body FROM notes WHERE stable_id = ?", active.stable_id, as: String).should eq("one\nchanged at home")
          pds_synced_roots(engine.db).should eq(0)
          home.db.scalar("SELECT count(*) FROM sync_peers").as(Int64).should eq(0)
        ensure
          engine.close
        end
      end
    end
  end

  # Predicted: after a diff sync the phone's file holds home's history, so
  # sending the file itself would carry it home again. The lean copy a sync
  # sends is no bigger than a fresh fork of the same note, and smaller than
  # the whole file. Sizes print with PDS_SIZES=1, for the handover.
  it "sends home a lean copy, no bigger than a fresh fork, after a diff sync" do
    pds_env do |app|
      pds_home do |home, host, gate, active|
        notes = Burl::Notes.new(home.db)
        notes.set_body(active.id, (1..200).map { |i| "line #{i} of a long note" }.join('\n'))
        home.save
        path = File.join(app, "phone.burl")
        Burl::PhoneEngine.pull_first(host.base_url, gate.code, active.stable_id, path)
        engine = Burl::PhoneEngine.open(path, "SM-S921U", app)
        begin
          20.times do |i|
            notes.append_body(active.id, "home edit #{i}")
            home.save
          end
          engine.sync(host.base_url, gate.code, active.stable_id)
          # The fixture fired: the phone now holds home's history.
          pds_synced_roots(engine.db).should be >= 20
          with_scratch_path do |whole|
            with_scratch_path do |lean|
              with_scratch_path do |fork|
                engine.db.publish_snapshot_to(whole)
                Burl::PhoneEngine.lean_copy(engine.db, lean)
                Burl::Fork.write!(home, active.id, fork)
                sizes = {whole: File.size(whole), lean: File.size(lean), fork: File.size(fork)}
                STDERR.puts "pds sizes: #{sizes}" if ENV["PDS_SIZES"]?
                sizes[:lean].should be <= sizes[:fork] + 4 * 4096
                sizes[:lean].should be < sizes[:whole]
                checked = Burl::Database.open(lean)
                begin
                  checked.db.scalar("SELECT count(*) FROM merkle_roots WHERE kind IN ('checkpoint', 'history')").as(Int64).should eq(0)
                  checked.db.scalar("SELECT count(*) FROM published_copies WHERE is_copy = 1").as(Int64).should eq(1)
                ensure
                  checked.close
                end
              end
            end
          end
        ensure
          engine.close
        end
      end
    end
  end
end
