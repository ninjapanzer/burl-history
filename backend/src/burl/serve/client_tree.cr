require "http/client"
require "json"
require "digest/sha256"
require "../sync_tree"

module Burl
  module Serve
    # A pull of a whole notebook by diff (plan 247, slice B; design note
    # 1930, "Pull and send by diff"). Kept beside `client.cr` so that file
    # stays under the 500-line shape limit.
    module Client
      # What `.sync_tree` brought back, and its size as decoded.
      record TreeAnswer, tree : SyncExchange::Tree, bytes : Int64

      # Asks home for the roots named in `want` and its live tree, minus
      # what the roots `held` reach (`POST /sync/tree`). Nil when home has
      # no such route (404), an older home, so the caller pulls `/burl` as
      # before. A signed credential also gets nil: home takes no signed body
      # on this route yet, and a pairing code or a session is what `pull`
      # and the Pull panel hold.
      def self.sync_tree(base_url : String, code : Credential, want : Array(String),
                         held : Array(String)) : TreeAnswer?
        return nil if code.is_a?(Signed)
        uri = URI.parse(base_url)
        target = at(base_url, Host::SYNC_TREE_ROUTE)
        request_headers = ask_keepalive(ask_gzip(headers(base_url, code, "POST", target), true))
        request_headers["Content-Type"] = "application/json"
        body = {want: want, held: held}.to_json
        response = silent_is_unreachable(base_url) do
          HTTP::Client.new(uri) do |http|
            http.connect_timeout = CONNECT_TIMEOUT
            bound(http)
            http.post(target, headers: request_headers, body: body)
          end
        end
        status, _ = settled(response.status_code, nil, response.headers)
        return nil if status == 404 # rule:treefallback
        raise refusal(response) unless settled_success?(response)
        raw = response.body
        unless Digest::SHA256.hexdigest(raw) == response.headers[Host::DIGEST_HEADER]?
          raise Corrupt.new("the pull from #{base_url} did not match its digest; nothing was kept")
        end
        TreeAnswer.new(SyncExchange::Tree.from_json(raw), raw.bytesize.to_i64)
      rescue Socket::ConnectError | Socket::Addrinfo::Error
        raise Unreachable.new(unreachable_sentence(base_url))
      end
    end
  end
end
