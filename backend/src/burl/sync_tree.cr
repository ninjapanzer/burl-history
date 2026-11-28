require "json"
require "./sync_exchange"

module Burl
  # The diff sync for a whole notebook: `pull` and `fetch`, the desk and the
  # Mac (plan 247, slice B; design note 1930, "Pull and send by diff").
  # The phone's exchange syncs one note; this one syncs the whole tree, so a
  # version is a root itself and needs no wrapper.
  #
  # A pull still writes a file and never merges: home's state is rebuilt
  # locally at the destination from the objects the desk holds plus the ones
  # home sent, and `merge` drains it as it drains a whole snapshot. Home's
  # history reaches the desk's notebook only after that merge
  # (`.keep_pulled!`), never at the pull: see that method for why.
  module SyncExchange
    # The scope of a desk's record of what it holds of a home's roots.
    TREE_SCOPE = "*"

    # A pulled file's marker: one `sync_peers` row under this scope names
    # the home it came from, and its `sync_peer_roots` name the home roots
    # the file carries and the ones the desk already held.
    PULLED_SCOPE = "pulled:*"

    # The temporary pin a rebuilt file checks home's live tree out from.
    PULLED_LIVE = "pulled:live"

    # One of home's root rows, as `/roots` lists it. A drain finds the base
    # of a plain copy by name, hash and time together, so all three travel
    # as home wrote them.
    record RootRow, name : String, hash : String, kind : String, created_at : String do
      include JSON::Serializable
    end

    # What home answers a pull with: its live root, the wanted roots' rows,
    # the objects of both that the desk lacks, and its rows outside the
    # tree.
    record Tree, live : String, roots : Array(RootRow), objects : Array(WireObject),
      notes : Array(NoteRow), retired : Array(RetiredRow), identity : Array(IdentityTable) do
      include JSON::Serializable
    end

    # What a pull asks home for, worked out on the desk from home's `/roots`:
    # `want`, the names of home's history to send; `held`, the hashes of
    # home's roots the desk already names; `carried`, the held rows the
    # rebuilt file needs so a drain picks the base a whole snapshot gives;
    # `held_names`, the names of home's history the desk already holds,
    # which its record lists after the merge whether or not they were
    # carried, so one the desk thins later is not asked for again.
    record PullPlan, want : Array(String), held : Array(String), carried : Array(RootRow),
      held_names : Array(String)

    # The plan for pulling from the home whose key is `peer`, given its
    # roots. `db` is nil for a `fetch`, which holds nothing. A home root is
    # wanted unless the desk names its hash, or the desk's record lists its
    # name: a root the desk held and has since thinned is never asked for
    # again. Home's pins are its bases for its own copies, never wanted.
    def self.plan_pull(db : Database?, theirs : Array(RootRow), peer : String) : PullPlan
      mine = db ? db.merkle.roots : [] of Merkle::Root
      named = mine.map(&.hash).to_set
      recorded = db ? recorded_roots(db, peer, TREE_SCOPE) : Set(String).new
      want = theirs.select do |row|
        HISTORY_KINDS.includes?(row.kind) && !named.includes?(row.hash) && !recorded.includes?(row.name) # rule:wantthinned
      end
      shared = theirs.select { |row| row.kind != Merkle::LIVE_ROOT && named.includes?(row.hash) }
      held_names = shared.compact_map { |row| row.name if HISTORY_KINDS.includes?(row.kind) }
      PullPlan.new(want.map(&.name), shared.map(&.hash).uniq!, carried_rows(mine, shared), held_names)
    end

    # The held rows a drain's base search can use, as `Import.discover_base`
    # reads them: the newest row both files hold with the same name, hash
    # and time (a merge-base pin not voting), and every shared row after
    # it. Older rows cannot change its answer. With no such row it ranks
    # every shared tree, so every one is carried. `sync_tree_spec.cr`
    # compares the base this gives with a whole snapshot's.
    private def self.carried_rows(mine : Array(Merkle::Root), shared : Array(RootRow)) : Array(RootRow)
      verbatim = mine.map { |r| {r.name, r.hash, r.created_at} }.to_set
      both = shared.select { |r| verbatim.includes?({r.name, r.hash, r.created_at}) }
      voters = both.reject { |r| Merkle.merge_base_pin?(r.name) }
      voters = both if voters.empty?
      return shared if voters.empty?
      since = voters.max_of(&.created_at)
      shared.select { |r| r.created_at >= since }
    end

    # Home's side of a pull: the rows named in `want`, oldest first, and
    # the objects of those roots and of the live tree that the roots in
    # `held` do not reach. A held hash home does not hold is ignored, so a
    # wrong list sends more, never less.
    def self.tree_down(db : Database, want : Array(String), held : Array(String)) : Tree
      merkle = db.merkle
      wanted = want.to_set
      rows = merkle.roots.select { |r| HISTORY_KINDS.includes?(r.kind) && wanted.includes?(r.name) }
        .sort_by! { |r| {r.created_at, r.name} }
      reached = Set(String).new
      latest = {} of String => String
      held.each { |hash| walk(merkle, hash, reached, latest) { } if merkle.object_kind(hash) } # rule:heldtrusted
      objects = [] of WireObject
      rows.each { |r| walk(merkle, r.hash, reached, latest) { |object| objects << object } }
      live = merkle.root_hash
      walk(merkle, live, reached, latest) { |object| objects << object }
      Tree.new(live, rows.map { |r| RootRow.new(r.name, r.hash, r.kind, r.created_at) }, objects,
        note_rows(db), retired_rows(db), tree_identity(db, objects))
    end

    # The identity tables, with the attribution rows cut to the lines this
    # payload carries. An attribution names its line's block object by hash
    # (`Attribution.content_hash`), so the rows for new lines are exactly
    # those naming a block sent here, and the writes they name. Sent whole,
    # burl.burl's would be 48,689 rows in 5.3 MB of pages on every pull
    # (measured 2026-11-28 on a `.backup` copy, v37).
    private def self.tree_identity(db : Database, objects : Array(WireObject)) : Array(IdentityTable)
      blocks = objects.compact_map { |o| o.hash if o.kind == "block" }.to_set
      writes = Set(String).new
      IDENTITY_TABLES.to_a.map do |table|
        columns = db.db.query_all("SELECT name FROM pragma_table_info(?) ORDER BY cid", table, as: String)
        rows = [] of Array(JSON::Any)
        db.db.query("SELECT #{columns.join(", ")} FROM #{table} ORDER BY rowid") do |rs|
          rs.each do
            cells = columns.map { rs.read.as(DB::Any) }
            next unless carried_identity?(table, columns, cells, blocks, writes)
            rows << cells.map { |cell| to_json_any(cell) }
          end
        end
        IdentityTable.new(table, columns, rows)
      end
    end

    # Whether one identity row travels. `writes` collects the write ids of
    # the attributions kept, which `IDENTITY_TABLES` lists before
    # `attribution_writes`.
    private def self.carried_identity?(table : String, columns : Array(String), cells : Array(DB::Any),
                                       blocks : Set(String), writes : Set(String)) : Bool
      case table
      when "line_attributions"
        hash = cells[columns.index!("content_hash")]
        keep = hash.is_a?(Bytes) && blocks.includes?(hash.hexstring) # rule:attrscope
        writes << cells[columns.index!("write_id")].as(String) if keep
        keep
      when "attribution_writes"
        writes.includes?(cells[columns.index!("write_id")].as(String))
      else
        true
      end
    end

    # Rebuilds home at `destination` from `tree` and the objects `source`
    # holds, so `merge` can drain it as it drains a whole snapshot: home's
    # live tree checked out, the wanted roots and the plan's carried rows
    # under home's own names and times, and a marker naming `peer` and the
    # home roots the file carries. Attachment bytes are reused from
    # `source` by content hash, or asked of `fetch`. Returns the file's
    # size. A failure leaves no file behind.
    def self.rebuild!(source : Database?, tree : Tree, plan : PullPlan, destination : String,
                      peer : String, & : String -> Bytes) : Int64
      raise Error.new("#{destination} already exists") if File.exists?(destination)
      bytes = {} of String => Bytes
      tree.notes.flat_map(&.attachments).map(&.content_hash).to_set.each do |hash|
        found = source.try { |db| local_bytes(db, hash) } || yield hash
        got = Attachments.content_digest(found)
        raise Error.new("attachment #{hash} arrived as #{got}") unless got == hash
        bytes[hash] = found
      end
      dest = Database.create(destination)
      begin
        fill!(dest, source, tree, plan, peer)
        live = Live.new("", tree.live, [] of WireObject, tree.notes, tree.retired, tree.identity)
        Checkout.revert!(dest, PULLED_LIVE, DeviceId.current) do |conn|
          match_attachments!(conn, live, bytes)
          copy_rows!(conn, live)
        end
        dest.db.exec "DELETE FROM merkle_roots WHERE name = ?", PULLED_LIVE
        dest.save
      rescue ex
        dest.close
        {"", "-wal", "-shm"}.each { |suffix| File.delete?("#{destination}#{suffix}") }
        raise ex
      end
      dest.close
      File.size(destination)
    end

    # The objects and root rows of a rebuilt file, in one write.
    private def self.fill!(dest : Database, source : Database?, tree : Tree, plan : PullPlan, peer : String) : Nil
      WriteTransaction.open(dest.db) do |conn|
        merkle = Merkle.new(conn)
        from = source.try(&.merkle)
        # In the order home walked them: a list delta's base and an
        # object's children always come earlier, or are held here.
        tree.objects.each do |object|
          object.base.try { |base| copy_held!(merkle, from, base) }
          children = expand(merkle, object)
          children.each { |child| copy_held!(merkle, from, child) }
          merkle.ingest!(object.hash, object.kind, object.body, children, base: object.base)
        end
        plan.carried.each { |row| copy_held!(merkle, from, row.hash) }
        rows = plan.carried + tree.roots
        rows.each do |row|
          conn.exec(<<-SQL, row.name, Merkle.bin(row.hash), row.kind, row.created_at)
            INSERT OR IGNORE INTO merkle_roots (name, hash, kind, reason, created_at)
            VALUES (:name, :hash, :kind, 'synced', :created_at)
            SQL
        end
        merkle.pin!(PULLED_LIVE, tree.live)
        conn.exec "INSERT INTO sync_peers (peer, scope, sync_id, synced_at) VALUES (?, ?, ?, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))",
          peer, PULLED_SCOPE, tree.live
        (rows.map(&.name) + plan.held_names).each do |name|
          conn.exec "INSERT OR IGNORE INTO sync_peer_roots (peer, scope, root_name) VALUES (?, ?, ?)", peer, PULLED_SCOPE, name
        end
      end
    end

    # Copies `hash` and everything under it from `from` into `merkle`,
    # stopping wherever `merkle` already has an object.
    private def self.copy_held!(merkle : Merkle, from : Merkle?, hash : String) : Nil
      return if merkle.object_kind(hash)
      from || raise Error.new("#{hash} neither arrived nor is held here")
      body = from.object(hash) || raise Error.new("#{hash} neither arrived nor is held here")
      kind = from.object_kind(hash) || raise Error.new("no kind for #{hash}")
      children = from.edges_of(hash)
      children.each { |child| copy_held!(merkle, from, child) }
      merkle.ingest!(hash, kind, body, children)
    end

    # After a merge of the pulled file at `copy`: home's history it carried
    # joins `db` under home's names and times, and `db`'s record for that
    # home lists every home root the file names, carried or already held.
    # Returns how many root rows were added; 0 for a file that is not a
    # pull.
    #
    # Only after the merge. A drain takes the base of a plain copy from the
    # newest root row both files hold with the same name, hash and time,
    # and home's newest checkpoint is its live tree. Added at the pull,
    # these rows would make the next merge take home's live tree as its
    # base, so none of home's edits since the last merge would land, and a
    # send would then undo them at home (`sync_tree_spec.cr`, "base").
    # Added now, they name the state just merged.
    def self.keep_pulled!(db : Database, copy : String) : Int32
      theirs = Database.open_reader(copy, query_only: false, checkpoint_on_close: false, read_only: true)
      begin
        peer = theirs.db.query_one?("SELECT peer FROM sync_peers WHERE scope = ?", PULLED_SCOPE, as: String)
        return 0 unless peer
        names = recorded_roots(theirs, peer, PULLED_SCOPE)
        rows = theirs.merkle.roots.select { |r| HISTORY_KINDS.includes?(r.kind) && names.includes?(r.name) }
        added = 0
        WriteTransaction.open(db.db) do |conn|
          merkle = Merkle.new(conn)
          rows.each do |row|
            copy_held!(merkle, theirs.merkle, row.hash)
            added += conn.exec(<<-SQL, row.name, Merkle.bin(row.hash), row.kind, row.created_at).rows_affected.to_i
              INSERT OR IGNORE INTO merkle_roots (name, hash, kind, reason, created_at)
              VALUES (:name, :hash, :kind, 'synced', :created_at)
              SQL
          end
          conn.exec(<<-SQL, peer, TREE_SCOPE, theirs.merkle.root_hash)
            INSERT INTO sync_peers (peer, scope, sync_id, synced_at)
            VALUES (:peer, :scope, :sync_id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
            ON CONFLICT (peer, scope) DO UPDATE SET sync_id = excluded.sync_id, synced_at = excluded.synced_at
            SQL
          names.each do |name|
            conn.exec "INSERT OR IGNORE INTO sync_peer_roots (peer, scope, root_name) VALUES (?, ?, ?)", peer, TREE_SCOPE, name # rule:recordheld
          end
        end
        added
      ensure
        theirs.close
      end
    end
  end
end
