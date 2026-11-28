require "../sync_exchange"

module Burl
  module Serve
    # The diff sync's routes (plan 247, slice B; design note 1930), beside
    # `/fork`, whose gate, holder and retirement they share. A phone that
    # gets a 404 here is talking to an older home and pulls `/fork` instead.
    class Host
      # POST /sync?note=<stable id>[&retire=<copy id>&root=<hash>]: what
      # `/fork` would answer, as a `SyncExchange::Payload` (JSON) instead of
      # a whole file. Home builds and pins the fork exactly as `/fork` does.
      # The payload carries home's history of the note that the phone lacks,
      # the fork's objects the phone lacks, and the fork's rows outside the
      # tree. `root=` is the retired fork's root, as on `/fork`; `have=` is
      # the root of the fork the phone holds now.
      SYNC_ROUTE = "/sync"

      # POST /sync/ack?note=<stable id>&copy=<copy id>: the phone applied the
      # payload sent with that copy id, so its roots join home's record of
      # what this phone holds. 204, or 404 when no such payload is waiting.
      SYNC_ACK_ROUTE = "/sync/ack"

      # Off makes both routes answer as an older home does (404), so a phone
      # falls back to `/fork`. On by default; a spec turns it off.
      property sync_enabled : Bool = true

      # Both routes from one line of `Host#handle`, which is at its
      # complexity limit.
      private def serve_sync_post(context : HTTP::Server::Context, path : String) : Nil
        path == SYNC_ROUTE ? serve_sync(context) : serve_sync_ack(context)
      end

      private def serve_sync(context : HTTP::Server::Context) : Nil
        return unless admitted?(context)
        return refuse(context, 404, "no route #{SYNC_ROUTE} on this host") unless @sync_enabled
        return refuse(context, 403, "forking is disabled on this host") unless @forks_enabled
        params = context.request.query_params
        stable_id = params["note"]?
        return refuse(context, 400, "POST #{SYNC_ROUTE}?note=<stable id> names the note to sync") unless stable_id
        note_id = Notes.new(@database.db).resolve_stable_id(stable_id)
        return refuse(context, 404, "no note #{stable_id} on this host") unless note_id
        holder = context.request.headers[SignedRequest::SIGNER_HEADER]? || Fork::CODE_HOLDER
        root = params["root"]?
        return refuse(context, 400, "root= names a tree by its 64 hex digits") if root && !root.matches?(/\A[0-9a-f]{64}\z/)
        retired = params["retire"]?.try { |copy_id| {copy_id, Fork.retire!(@database, copy_id, root, holder)} }

        result, file, digest = keeping_alive(context) do
          stem = File.join(@spool, "burl-sync-#{Process.pid}-#{Random::Secure.hex(6)}")
          made = begin
            fork_file(note_id, stable_id, "#{stem}.burl", holder)
          rescue ex : Fork::Error
            return refuse(context, 409, ex.message || "the fork could not be written")
          end
          begin
            fork = Database.open("#{stem}.burl")
            begin
              # `have=`: the fork root the phone holds now. Trusted only as
              # far as home holds it too; anything else sends more, never less.
              have = params["have"]?
              held = have && have.matches?(/\A[0-9a-f]{64}\z/) && @database.merkle.object_kind(have) ? [have] : [] of String
              payload = SyncExchange.down(@database, holder, stable_id, held, fork: fork, copy_id: made.copy_id)
              SyncExchange.pending!(@database, holder, stable_id, made.copy_id, payload.versions.map(&.name))
              File.write("#{stem}.json", payload.to_json)
            ensure
              fork.close
            end
          ensure
            {"", "-wal", "-shm"}.each { |suffix| File.delete?("#{stem}.burl#{suffix}") }
          end
          opened, sum = spooled("#{stem}.json")
          {made, opened, sum}
        end
        deliver_spooled(context, SYNC_ROUTE, stable_id, result, file, digest, retired)
      end

      private def serve_sync_ack(context : HTTP::Server::Context) : Nil
        return unless admitted?(context)
        return refuse(context, 404, "no route #{SYNC_ACK_ROUTE} on this host") unless @sync_enabled
        return refuse(context, 403, "forking is disabled on this host") unless @forks_enabled
        params = context.request.query_params
        stable_id = params["note"]?
        copy_id = params["copy"]?
        return refuse(context, 400, "POST #{SYNC_ACK_ROUTE}?note=<stable id>&copy=<copy id>") unless stable_id && copy_id
        holder = context.request.headers[SignedRequest::SIGNER_HEADER]? || Fork::CODE_HOLDER
        unless SyncExchange.confirm!(@database, holder, stable_id, copy_id)
          return refuse(context, 404, "no sync #{copy_id} is waiting for this phone")
        end
        context.response.status_code = 204
        log("204 #{SYNC_ACK_ROUTE} #{stable_id} #{copy_id}")
      end
    end
  end
end
