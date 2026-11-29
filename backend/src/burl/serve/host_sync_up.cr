require "../sync_up"

module Burl
  module Serve
    # The up direction by diff (plan 247, slice B; design note 1930, "Up by
    # diff"): a phone's upload and the desk's send as the objects home
    # lacks, drained from objects. Beside `host_sync.cr`, whose gate and
    # switch they share. A 404 here is an older home, and the sender
    # uploads its whole file to `/receive` as before.
    class Host
      # POST /sync/up with a JSON body, a `SyncExchange::Up`. Answers what
      # `/receive` answers for a drain, as JSON. 409 with `{"lacking":
      # [digests]}` when it names attachment bytes home does not hold:
      # the sender posts each to `/sync/up/file` and asks again. Any other
      # 409 is a drain refused (a missing child, a refused base), and the
      # sender uploads its whole file to `/receive`, which answers it as a
      # file would be answered.
      SYNC_UP_ROUTE = "/sync/up"

      # POST /sync/up/file?digest=<sha-256 hex> with an attachment's bytes
      # as the body: kept here by digest, with no note, for the drain that
      # names them. 204, or 400 when the bytes are not that digest's.
      SYNC_UP_FILE_ROUTE = "/sync/up/file"

      # The largest `/sync/up` body or attachment taken: as `/receive`'s.
      private def sync_up_cap : Int64
        @max_receive_bytes
      end

      private def serve_sync_up(context : HTTP::Server::Context) : Nil
        return refuse(context, 404, "no route #{SYNC_UP_ROUTE} on this host") unless @sync_enabled # rule:upoff
        with_up_spool(context, "json") do |path|
          up = begin
            File.open(path) { |file| SyncExchange::Up.from_json(file) }
          rescue JSON::ParseException | JSON::SerializableError
            return refuse(context, 400, "POST #{SYNC_UP_ROUTE} takes a SyncExchange::Up as JSON")
          end
          lacking = SyncExchange.lacking(@database, up)
          unless lacking.empty?
            context.response.status_code = 409
            context.response.content_type = "application/json"
            {lacking: lacking}.to_json(context.response)
            log("409 #{SYNC_UP_ROUTE} #{lacking.size} attachment(s) lacking")
            next
          end
          result = keeping_alive(context) { drain_up(context, up) } || next
          log("200 #{SYNC_UP_ROUTE} #{up.objects.size} objects (#{result.nothing_to_do ? "nothing to do" : "#{result.conflict_count} conflict(s)"})")
          context.response.content_type = "application/json"
          JSON.build(context.response) do |json|
            json.object do
              json.field "nothing_to_do", result.nothing_to_do
              json.field "theirs_root", up.root
              if result.nothing_to_do
                json.field "detail", result.detail
              else
                json.field "import_id", result.import_id
                json.field "merged_root", result.merged_root
                json.field "conflict_count", result.conflict_count
                json.field "reorders_declined", result.reorders_declined
              end
            end
          end
        end
      end

      private def serve_sync_up_file(context : HTTP::Server::Context) : Nil
        return refuse(context, 404, "no route #{SYNC_UP_FILE_ROUTE} on this host") unless @sync_enabled
        digest = context.request.query_params["digest"]?
        unless digest && digest.matches?(/\A[0-9a-f]{64}\z/)
          return refuse(context, 400, "POST #{SYNC_UP_FILE_ROUTE}?digest=<64 hex digits> names the bytes it sends")
        end
        with_up_spool(context, "bytes") do |path|
          bytes = File.open(path, &.getb_to_end)
          unless Attachments.content_digest(bytes) == digest # rule:updigest
            next refuse(context, 400, "the bytes sent are not #{digest}")
          end
          WriteTransaction.open(@database.db) { |conn| Attachments.store_file(conn, digest, bytes, nil) }
          context.response.status_code = 204
          log("204 #{SYNC_UP_FILE_ROUTE} #{digest[0, 12]} #{bytes.size} bytes")
        end
      end

      # Ingests `up` and drains it, then saves: nil once a refusal is
      # written. The pin `ingest_up!` set goes on every path.
      private def drain_up(context : HTTP::Server::Context, up : SyncExchange::Up) : Import::Result?
        pin = begin
          SyncExchange.ingest_up!(@database, up)
        rescue ex : SyncExchange::Error | Merkle::Error
          return refuse(context, 409, "the sent objects were refused: #{ex.message}")
        end
        merged = begin
          Import.apply_objects!(@database, up, "burl-sync-up-#{Process.pid}-#{Random::Secure.hex(6)}")
        rescue ex : Import::Refused | Merkle::Error | UnknownSchemaRefused | NewerFileRefused | HeldElsewhereRefused
          return refuse_drain(context, ex)
        ensure
          SyncExchange.release_up!(@database, pin)
        end
        @database.save unless merged.nothing_to_do
        merged
      end

      # The body of an admitted `/sync/up` or `/sync/up/file` request,
      # spooled to a file the block reads, which is deleted after. Admitted
      # as `/sync/tree` is (`#tree_body`): a signed request states its
      # length and is refused over the cap on that alone, then passes a
      # push's head check before a byte is read, and its body is checked
      # against the request signature once spooled. Any other credential is
      # admitted as on every route, then held to the same cap.
      private def with_up_spool(context : HTTP::Server::Context, kind : String, & : String ->) : Nil
        signed = context.request.headers.has_key?(SignedRequest::SIGNER_HEADER) &&
                 !bearer_token(context) && !session_valid?(context)
        declared = context.request.headers["Content-Length"]?.try(&.to_i64?)
        head = nil.as({String, String}?)
        route = context.request.path
        if signed
          return refuse(context, 411, "a signed POST #{route} states its Content-Length") unless declared
          return up_too_big(context, route) if declared > sync_up_cap
          head = admit_signed_push(context, declared) || return # rule:uphead
        else
          return unless admitted?(context)
          return up_too_big(context, route) if declared && declared > sync_up_cap
        end
        return refuse(context, 403, "receiving is disabled on this host") unless @receive_enabled
        path = File.join(@spool, "burl-sync-up-#{Process.pid}-#{Random::Secure.hex(6)}.#{kind}")
        begin
          digest = OpenSSL::Digest.new("SHA256")
          written = up_spool(context.request.body, path, digest) || return up_too_big(context, route)
          if declared && written != declared
            return refuse(context, 400, "the #{route} body ended before its Content-Length")
          end
          if (signer = head) && !signed_body_admit?(context, signer[0], signer[1], digest.final.hexstring) # rule:upsigned
            return refuse(context, 401, SIGNED_BODY_REFUSED)
          end
          yield path
        ensure
          File.delete?(path)
        end
      end

      # Copies `source` into `path`, hashing it: the bytes written, or nil
      # past the cap.
      private def up_spool(source : IO?, path : String, digest : OpenSSL::Digest) : Int64?
        written = 0_i64
        File.open(path, "wb") do |file|
          next unless source
          buffer = Bytes.new(64 * 1024)
          while (read = source.read(buffer)) > 0
            written += read
            return nil if written > sync_up_cap
            file.write(buffer[0, read])
            digest.update(buffer[0, read])
          end
        end
        written
      end

      private def up_too_big(context : HTTP::Server::Context, route : String) : Nil
        refuse(context, 413, "a #{route} body over #{sync_up_cap} bytes is not allowed")
      end
    end
  end
end
