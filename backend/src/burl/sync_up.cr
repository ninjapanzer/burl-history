require "json"
require "./sync_exchange"

module Burl
  # The up direction of the diff sync (plan 247, slice B; design note 1930,
  # "Up by diff"): a phone's upload and the desk's send, as the objects of
  # the sender's live tree home lacks and the sender's rows outside the
  # tree. Home ingests them through `Merkle#ingest!` and drains them with
  # `Import.apply_objects!`, the same merge a copy file gets.
  module SyncExchange
    # One attachment of a note as the drain from objects reads it: what
    # `Import.attachment_rows` reads off a file, plus an `sqlar` row's own
    # mode and mtime. The bytes travel apart, by `digest`.
    record UpAttachment, filename : String, kind : String, digest : String?, size : Int64,
      mime : String?, present : Bool, role : String, external_path : String?,
      mode : Int64? = nil, mtime : Int64? = nil do
      include JSON::Serializable
    end

    # A note's rows outside the tree, for the up direction: its times and
    # view, and every attachment, shortcuts and absent handles included.
    record UpNote, stable_id : String, created_at : String, updated_at : String,
      view : String?, attachments : Array(UpAttachment) do
      include JSON::Serializable
    end

    # One `file_settings` row, evidence included (ADR-0040 section 6).
    record SettingRow, key : String, value : String, updated_at : String, device : String do
      include JSON::Serializable
    end

    # One `published_copies` claim of the sender's: a lineage it is a copy
    # of (`is_copy = 1`).
    record ClaimRow, copy_id : String, fork_root : String do
      include JSON::Serializable
    end

    # A note's line ordinals, by line stable id, for its body and its
    # guidance. No hash covers an ordinal, but the merge reads theirs' to
    # place lines both sides inserted at one spot, so a drain from objects
    # that made fresh ones would interleave them as a file drain does not.
    record Ordinals, stable_id : String, lines : Array({String, String}),
      guidance : Array({String, String}) do
      include JSON::Serializable
    end

    # What the sender sends home. `root` is its live tree, whose objects
    # home lacks are in `objects` (oldest first, list deltas as down). The
    # rest is what a drain reads of a copy file and no hash covers: its
    # lineage claims, its named roots (for the base), its notes' rows, the
    # line ordinals of each note whose object it sends, remarks'
    # retirement, identity rows, settings, and what its own imports
    # recorded about skipped attachments.
    record Up, root : String, objects : Array(WireObject), claims : Array(ClaimRow),
      roots : Array(RootRow), notes : Array(UpNote), ordinals : Array(Ordinals),
      retired : Array(RetiredRow), identity : Array(IdentityTable), settings : Array(SettingRow),
      skips : Array({String, String}), drains : Array({String, String}) do
      include JSON::Serializable
    end

    # What `db` sends home: its live tree minus what the roots `held`
    # reach, which home holds too. A held hash `db` lacks is skipped, so a
    # wrong list sends more, never less. With `whole_identity` the identity
    # tables go whole (a phone's file is one note's fork); without it the
    # attribution rows are cut to the lines sent, as a pull cuts them.
    def self.up(db : Database, held : Array(String), whole_identity : Bool = false) : Up
      merkle = db.merkle
      reached = Set(String).new
      latest = {} of String => String
      held.each { |hash| walk(merkle, hash, reached, latest) { } if merkle.object_kind(hash) }
      objects = [] of WireObject
      root = merkle.root_hash
      walk(merkle, root, reached, latest) { |object| objects << object }
      identity = whole_identity ? identity_rows(db) : tree_identity(db, objects)
      settings, skips, drains = db.db.using_connection do |conn|
        {FileSettings.rows_on(conn).values.map { |p| SettingRow.new(p.key, p.value, p.updated_at, p.device) },
         Import.recorded_skips(conn, "main", ""), Import.unsettled_old_drains(conn, "main", "")}
      end
      sent = objects.compact_map { |o| note_stable_id(o.body) if o.kind == "note" }.uniq!
      Up.new(root, objects, claim_rows(db), up_roots(db), up_notes(db), up_ordinals(db, sent),
        retired_rows(db), identity, settings, skips, drains)
    end

    # The line ordinals of the notes `sent`, in stored order.
    private def self.up_ordinals(db : Database, sent : Array(String)) : Array(Ordinals)
      sent.map do |sid|
        lines = db.db.query_all(<<-SQL, sid, as: {String, String})
          SELECT b.stable_id, b.ordinal FROM blocks b JOIN notes n ON n.id = b.note_id
          WHERE n.stable_id = ? ORDER BY b.ordinal
          SQL
        guidance = db.db.query_all(<<-SQL, sid, as: {String, String})
          SELECT g.stable_id, g.ordinal FROM guidance_blocks g JOIN notes n ON n.id = g.note_id
          WHERE n.stable_id = ? ORDER BY g.ordinal
          SQL
        Ordinals.new(sid, lines, guidance)
      end
    end

    # The content digests of `up`'s attachments whose bytes `db` holds in
    # no `sqlar` row and no chunked `files` row. A shortcut and an absent
    # handle carry no bytes.
    def self.lacking(db : Database, up : Up) : Array(String)
      wanted = up.notes.flat_map(&.attachments).select { |a| a.kind != "shortcut" && a.present }.compact_map(&.digest).uniq!
      wanted.reject { |digest| held_bytes?(db, digest) }
    end

    # Whether `db` holds bytes whose digest is `digest`.
    def self.held_bytes?(db : Database, digest : String) : Bool
      return true if db.db.query_one?("SELECT 1 FROM sqlar WHERE content_hash = ? LIMIT 1", digest, as: Int64)
      db.db.query_one?(<<-SQL, digest, as: Int64) ? true : false
        SELECT 1 FROM files f
        WHERE f.content_hash = ? AND (f.size_raw = 0 OR EXISTS (SELECT 1 FROM file_chunks c WHERE c.file_id = f.id))
        LIMIT 1
        SQL
    end

    # The name of home's pin on an upload in flight, `sync-up:<id>`. A
    # drain's base discovery leaves these out (`Import.discover_base`).
    UP_PIN_PREFIX = "sync-up:"

    # How long a pin on an upload in flight is kept before the next
    # upload drops it, for the one a crash left between its ingest and
    # its release.
    UP_PIN_MAX_AGE = 1.day

    # Stores `up`'s objects in `db` and pins its root, in one write
    # transaction, so they land whole or not at all and nothing they add
    # is left unreferenced if the drain then refuses. Returns the pin's
    # name, for `.release_up!`. Every object passes `Merkle#ingest!`'s hash
    # check over its body and full list. That check does not need a child
    # to be stored, so this one does: every child each received object
    # names, and the root itself, must be held once the objects are in
    # (the drain from objects runs no adoption checks).
    def self.ingest_up!(db : Database, up : Up) : String
      pin = "#{UP_PIN_PREFIX}#{Random::Secure.hex(8)}"
      WriteTransaction.open(db.db) do |conn|
        stale = (Time.utc - UP_PIN_MAX_AGE).to_rfc3339(fraction_digits: 3)
        conn.exec "DELETE FROM merkle_roots WHERE kind = 'pin' AND name LIKE ? AND created_at < ?",
          "#{UP_PIN_PREFIX}%", stale
        merkle = Merkle.new(conn)
        lists = [] of Array(String)
        up.objects.each do |object|
          children = expand(merkle, object)
          merkle.ingest!(object.hash, object.kind, object.body, children, base: object.base)
          lists << children
        end
        lists.each_with_index do |children, i|
          missing = children.find { |child| merkle.object_kind(child).nil? } # rule:upclosure
          raise Error.new("#{up.objects[i].hash} names #{missing}, which neither arrived nor is here") if missing
        end
        raise Error.new("the root #{up.root} neither arrived nor is here") unless merkle.object_kind(up.root) == "root"
        merkle.pin!(pin, up.root)
      end
      pin
    end

    # Drops the pin `.ingest_up!` set, once the drain has committed (and
    # pinned theirs' root under its own record) or refused.
    def self.release_up!(db : Database, pin : String) : Nil
      WriteTransaction.open(db.db) do |conn|
        conn.exec "DELETE FROM merkle_roots WHERE name = ? AND kind = 'pin'", pin
      end
    end

    # One identity cell as it travels, back as a cell (a BLOB arrives as
    # `{"b64": ...}`).
    def self.cell(value : JSON::Any) : DB::Any
      from_json_any(value)
    end

    # The bytes of any attachment in `db` whose content digest is
    # `digest`, for the sender to send when home asks.
    def self.bytes_of(db : Database, digest : String) : Bytes?
      local_bytes(db, digest)
    end

    private def self.claim_rows(db : Database) : Array(ClaimRow)
      db.db.query_all("SELECT copy_id, fork_root FROM published_copies WHERE is_copy = 1 ORDER BY copy_id",
        as: {String, Bytes}).map { |(id, root)| ClaimRow.new(id, Merkle.hex(root)) }
    end

    # The sender's named roots, but not the history the diff sync brought
    # from home ('synced'), which names home's versions under wrappers
    # home never held.
    private def self.up_roots(db : Database) : Array(RootRow)
      db.db.query_all(<<-SQL, as: {String, Bytes, String, String})
        SELECT name, hash, kind, created_at FROM merkle_roots
        WHERE reason IS NULL OR reason <> 'synced' ORDER BY rowid
        SQL
        .map { |(name, hash, kind, at)| RootRow.new(name, Merkle.hex(hash), kind, at) }
    end

    private def self.up_notes(db : Database) : Array(UpNote)
      db.db.using_connection do |conn|
        rows = Import.attachment_rows(conn, "main")
        modes = {} of String => {Int64, Int64}
        conn.query("SELECT name, mode, mtime FROM sqlar") do |rs|
          rs.each { modes[rs.read(String)] = {rs.read(Int64), rs.read(Int64)} }
        end
        conn.query_all("SELECT stable_id, created_at, updated_at, view FROM notes ORDER BY stable_id",
          as: {String, String, String, String?}).map do |(sid, created, updated, view)|
          attachments = (rows[sid]? || [] of Import::AttachmentRow).map do |a|
            mode, mtime = a.kind.sqlar? ? (modes[a.key]? || {nil, nil}) : {nil, nil}
            UpAttachment.new(a.filename, a.kind.to_s.downcase, a.digest, a.size, a.mime, a.present, a.role,
              a.external_path, mode, mtime)
          end
          UpNote.new(sid, created, updated, view, attachments)
        end
      end
    end
  end
end
