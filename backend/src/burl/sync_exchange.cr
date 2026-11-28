require "json"

module Burl
  # The diff sync's exchange (plan 247, slice B; design note 1930): what one
  # side holds of a note's history that a peer lacks, as objects, and how the
  # peer stores it. Home to phone only so far. The phone's own changes going
  # up wait on Paul's answer to the diff sync review, item 5.
  #
  # Every read of a child list goes through `Merkle#edges_of` and every write
  # of an object through `Merkle#ingest!`, the storage seam slice C relies on
  # (note 1930). Nothing here runs SQL on `object_edges`.
  module SyncExchange
    # Root kinds whose versions travel. `live` is the moment's tree and is
    # always also the newest checkpoint; pins are bases and copies, not
    # history.
    HISTORY_KINDS = {"checkpoint", "history"}

    # A list entry naming a run of the base list instead of a hash:
    # `=<start>:<count>`.
    COPY_PREFIX = '='

    # One root of the sender's, seen through the scope note: the root's
    # name, kind and time, and the hash of the scope note's version in it.
    record Version, name : String, kind : String, created_at : String, note : String do
      include JSON::Serializable
    end

    # One object as it travels. `list` is the full child list when `base` is
    # nil; otherwise each entry is a child hash or a `=start:count` run of
    # `base`'s list, which the receiver holds.
    record WireObject, hash : String, kind : String, body : String,
      list : Array(String), base : String? = nil do
      include JSON::Serializable
    end

    record Payload, versions : Array(Version), objects : Array(WireObject) do
      include JSON::Serializable
    end

    class Error < Exception
    end

    # Every checkpoint and history root `db` holds, oldest first, with the
    # version of `scope` (a note's stable id) in it. A root in which the
    # scope note sits under other parents than today is skipped: the path is
    # walked by stable id from the top, as the note's ancestors are now.
    def self.versions(db : Database, scope : String) : Array(Version)
      path = scope_path(db, scope)
      merkle = db.merkle
      merkle.roots.select { |r| HISTORY_KINDS.includes?(r.kind) }
        .sort_by! { |r| {r.created_at, r.name} }
        .compact_map do |root|
          note = locate(merkle, root.hash, path)
          Version.new(root.name, root.kind, root.created_at, note) if note
        end
    end

    # What `peer` lacks of `db`'s history of `scope`, given that it holds the
    # versions named in `db`'s sync record for that peer, plus `held_roots`
    # (hashes the caller knows the peer holds, such as its current fork's
    # root). Objects come oldest version first and children before parents,
    # so every list delta's base reaches the peer before the object that
    # uses it.
    def self.down(db : Database, peer : String, scope : String,
                  held_roots : Array(String) = [] of String) : Payload
      merkle = db.merkle
      recorded = recorded_roots(db, peer, scope)
      all = versions(db, scope)
      held = Set(String).new
      latest = {} of String => String
      all.select { |v| recorded.includes?(v.name) }.each { |v| walk(merkle, v.note, held, latest) { } }
      held_roots.each { |h| walk(merkle, h, held, latest) { } }
      fresh = all.reject { |v| recorded.includes?(v.name) }
      objects = [] of WireObject
      fresh.each do |version|
        walk(merkle, version.note, held, latest) { |object| objects << object }
      end
      Payload.new(fresh, objects)
    end

    # Stores `payload` in `db`, the receiving side: every object through
    # `Merkle#ingest!`, then one root per version, under the sender's name,
    # pointing at a one-note tree that wraps the sender's version of the
    # scope note. The wrapper is built here and never travels. In one write
    # transaction, so a payload lands whole or not at all.
    def self.apply!(db : Database, payload : Payload) : Nil
      WriteTransaction.open(db.db) do |conn|
        merkle = Merkle.new(conn)
        payload.objects.each do |object|
          merkle.ingest!(object.hash, object.kind, object.body, expand(merkle, object), base: object.base)
        end
        payload.versions.each do |version|
          raise Error.new("version #{version.name} names #{version.note}, which did not arrive") unless merkle.object_kind(version.note)
          wrapper = Merkle::Blob.of("root", Merkle.serialize_root(1, false), [version.note])
          merkle.ingest!(wrapper.hash, wrapper.kind, wrapper.text, wrapper.children)
          conn.exec(<<-SQL, version.name, Merkle.bin(wrapper.hash), version.kind, version.created_at)
            INSERT OR IGNORE INTO merkle_roots (name, hash, kind, reason, created_at)
            VALUES (:name, :hash, :kind, 'synced', :created_at)
            SQL
        end
      end
    end

    # Records that `peer` now holds the roots `names` as well as those it was
    # recorded holding, after the sync `sync_id`. Called once the peer has
    # them, never before.
    def self.record!(db : Database, peer : String, scope : String, sync_id : String,
                     names : Enumerable(String)) : Nil
      WriteTransaction.open(db.db) do |conn|
        conn.exec(<<-SQL, peer, scope, sync_id)
          INSERT INTO sync_peers (peer, scope, sync_id, synced_at)
          VALUES (:peer, :scope, :sync_id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
          ON CONFLICT (peer, scope) DO UPDATE SET sync_id = excluded.sync_id, synced_at = excluded.synced_at
          SQL
        names.each do |name|
          conn.exec "INSERT OR IGNORE INTO sync_peer_roots (peer, scope, root_name) VALUES (?, ?, ?)", peer, scope, name
        end
      end
    end

    # The root names `db` has recorded `peer` holding for `scope`.
    def self.recorded_roots(db : Database, peer : String, scope : String) : Set(String)
      db.db.query_all("SELECT root_name FROM sync_peer_roots WHERE peer = ? AND scope = ?",
        peer, scope, as: String).to_set
    end

    # The stable ids from a top-level note down to `scope`, by today's
    # parents.
    private def self.scope_path(db : Database, scope : String) : Array(String)
      path = db.db.query_all(<<-SQL, scope, as: String)
        WITH RECURSIVE up(id, parent_id, stable_id, depth) AS (
          SELECT id, parent_id, stable_id, 0 FROM notes WHERE stable_id = :scope
          UNION ALL
          SELECT n.id, n.parent_id, n.stable_id, up.depth + 1 FROM notes n JOIN up ON n.id = up.parent_id)
        SELECT stable_id FROM up ORDER BY depth DESC
        SQL
      raise Error.new("no note #{scope}") if path.empty?
      path
    end

    # The hash of the note at the end of `path` in the tree `root`, or nil
    # when a step of the path is not there.
    private def self.locate(merkle : Merkle, root : String, path : Array(String)) : String?
      current = merkle.root_children(root)
      found = nil.as(String?)
      path.each do |stable_id|
        found = current.find { |child| note_stable_id(merkle.object(child)) == stable_id }
        return nil unless found
        current = merkle.note_object(found).children
      end
      found
    end

    # The stable id a note object's body opens with (after its tag), or nil
    # for any other object.
    private def self.note_stable_id(body : String?) : String?
      return nil unless body
      match = body.match(/\A\d+:burl-note-v\d+,32:([0-9a-f]{32}),/)
      match && match[1]
    end

    # Walks the closure of `hash` children first, skipping what `held`
    # already has, yielding each new object as it travels, and adding it to
    # `held`. `latest` maps a note's stable id to the newest version the
    # peer holds, which is the base of the next version's list delta.
    private def self.walk(merkle : Merkle, hash : String, held : Set(String),
                          latest : Hash(String, String), &block : WireObject ->) : Nil
      return if held.includes?(hash)
      children = merkle.edges_of(hash)
      children.each { |child| walk(merkle, child, held, latest, &block) }
      return if held.includes?(hash)
      body = merkle.object(hash) || raise Error.new("no object #{hash}")
      kind = merkle.object_kind(hash) || raise Error.new("no kind for #{hash}")
      stable_id = kind == "note" ? note_stable_id(body) : nil
      base = stable_id ? latest[stable_id]? : nil
      list = base ? encode(merkle.edges_of(base), children) : children
      block.call(WireObject.new(hash, kind, body, list, base))
      held << hash
      latest[stable_id] = hash if stable_id
    end

    # `children` as runs of `base` and literal hashes. A run is taken
    # wherever consecutive children sit at consecutive places in `base`.
    def self.encode(base : Array(String), children : Array(String)) : Array(String)
      index = {} of String => Int32
      base.each_with_index { |h, i| index[h] = i unless index.has_key?(h) }
      entries = [] of String
      run_start = -1
      run_length = 0
      flush = -> do
        entries << "#{COPY_PREFIX}#{run_start}:#{run_length}" if run_length > 0
        run_length = 0
      end
      children.each do |child|
        at = index[child]?
        if at && run_length > 0 && at == run_start + run_length
          run_length += 1
        else
          flush.call
          if at
            run_start = at
            run_length = 1
          else
            entries << child
          end
        end
      end
      flush.call
      entries
    end

    # The full child list of a wire object.
    private def self.expand(merkle : Merkle, object : WireObject) : Array(String)
      base = object.base
      return object.list unless base
      base_list = merkle.edges_of(base)
      raise Error.new("#{object.hash}: its delta base #{base} is not here") if base_list.empty? && !merkle.object_kind(base)
      children = [] of String
      object.list.each do |entry|
        if entry.starts_with?(COPY_PREFIX)
          start, count = entry[1..].split(':').map(&.to_i)
          raise Error.new("#{object.hash}: run #{entry} is outside its base") if start < 0 || count < 1 || start + count > base_list.size
          children.concat(base_list[start, count])
        else
          children << entry
        end
      end
      children
    end
  end
end
