require "../sync_tree"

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

      # POST /sync/tree with a JSON body `{"want": [root names], "held":
      # [root hashes]}`: a pull of the whole notebook by diff, the desk's and
      # the Mac's (design note 1930, "Pull and send by diff"). Answers a
      # `SyncExchange::Tree`, gzipped when asked. Home keeps no record for
      # it: the desk says what it holds, and a held hash home lacks is
      # ignored. A paired machine signs the body's SHA-256, as a push signs
      # its file's (`#tree_body`).
      SYNC_TREE_ROUTE = "/sync/tree"

      # The largest `/sync/tree` body taken: room for about 60,000 hashes.
      SYNC_TREE_MAX_BODY = 8 * 1024 * 1024

      # Off makes every sync route answer as an older home does (404), so a
      # phone falls back to `/fork` and a pull to `/burl`. On by default; a
      # spec turns it off.
      property sync_enabled : Bool = true

      # The sync routes from one line of `Host#handle`, which is at its
      # complexity limit.
      private def serve_sync_post(context : HTTP::Server::Context, path : String) : Nil
        case path
        when SYNC_ROUTE      then serve_sync(context)
        when SYNC_TREE_ROUTE then serve_sync_tree(context)
        else                      serve_sync_ack(context)
        end
      end

      private def serve_sync_tree(context : HTTP::Server::Context) : Nil
        body = tree_body(context) || return
        return refuse(context, 404, "no route #{SYNC_TREE_ROUTE} on this host") unless @sync_enabled
        asked = begin
          parsed = JSON.parse(body)
          {parsed["want"].as_a.map(&.as_s), parsed["held"].as_a.map(&.as_s)}
        rescue JSON::ParseException | KeyError | TypeCastError
          return refuse(context, 400, "POST #{SYNC_TREE_ROUTE} takes {\"want\": [root names], \"held\": [root hashes]}")
        end
        want, held = asked
        return refuse(context, 400, "held names trees by their 64 hex digits") unless held.all?(&.matches?(/\A[0-9a-f]{64}\z/))
        file, digest = keeping_alive(context) do
          stem = File.join(@spool, "burl-sync-tree-#{Process.pid}-#{Random::Secure.hex(6)}.json")
          File.write(stem, SyncExchange.tree_down(@database, want, held).to_json)
          spooled(stem)
        end
        begin
          response = context.response
          response.headers[DIGEST_HEADER] = digest.final.hexstring
          response.content_type = "application/json"
          encoded_body(context, file.size, gzip_accepted?(context.request)) { |sink| IO.copy(file, sink) }
          log("200 #{SYNC_TREE_ROUTE} #{want.size} wanted, #{held.size} held, #{file.size} bytes")
        ensure
          file.close
        end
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

      # A `/sync/tree` request's body, once the request is admitted, or nil
      # once the refusal is written. A signed request is admitted by its
      # signature over the body's SHA-256, so the body, at most
      # SYNC_TREE_MAX_BODY bytes, is read first; any other credential is
      # admitted as on every route, before the body is read.
      private def tree_body(context : HTTP::Server::Context) : String?
        signed = context.request.headers.has_key?(SignedRequest::SIGNER_HEADER) &&
                 !bearer_token(context) && !session_valid?(context)
        return nil unless signed || admitted?(context)
        buffer = IO::Memory.new
        context.request.body.try { |io| IO.copy(io, buffer, SYNC_TREE_MAX_BODY + 1) }
        if buffer.size > SYNC_TREE_MAX_BODY
          refuse(context, 413, "a #{SYNC_TREE_ROUTE} body over #{SYNC_TREE_MAX_BODY} bytes is not allowed")
          return nil
        end
        body = buffer.to_s
        if signed
          case signed_admit(context, SignedRequest.body_sha256(body)) # rule:treesigned
          in Signed::Admitted
            nil
          in Signed::Refused
            refuse_unlinked(context)
            return nil
          in Signed::Stopped
            refuse_stopped(context)
            return nil
          end
        end
        body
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
