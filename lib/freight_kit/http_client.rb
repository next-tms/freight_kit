module FreightKit
  # Thin wrapper around HTTPX that negotiates Brotli/Zstandard compression, keeps connections
  # open between requests and revalidates cached responses with conditional requests (ETag/Last-Modified).
  #
  # The cache defaults to {FreightKit.cache}, and the logger to the host Rails/Hanami app's logger. Both are hookable:
  #
  #   FreightKit::HTTPClient.cache = Rails.cache
  #   FreightKit::HTTPClient.logger = Rails.logger
  class HTTPClient
    # Seconds. A slow carrier must not hold the caller's threads, so the total covers every retry: one connect plus one
    # read. Callers waiting on slow APIs pass a longer `read_timeout:`, which raises the total to match.
    TIMEOUTS = { connect_timeout: 5.seconds, read_timeout: 1.minute, total_request_timeout: 65.seconds, write_timeout: 1.minute }.freeze
    USER_AGENT = "freight_kit/#{VERSION} #{HTTPX::Options::USER_AGENT}".freeze

    @sessions = Concurrent::Map.new

    class << self
      def cache = @cache || FreightKit.cache

      def cache=(store)
        @cache = store
        reset
      end

      # @return [HTTPX::Plugins::Cookies::Jar] A jar for `cookies:`, which keeps the cookies that responses set.
      def cookie_jar = session(nil, cookies: true).make_jar

      def get(url, **) = request(:get, url, **)
      def logger = @logger || framework_logger || ::Logger.new($stdout, level: ENV.fetch('LOG_LEVEL', 'info'))

      def logger=(logger)
        @logger = logger
        reset
      end

      def post(url, **) = request(:post, url, **)

      # @param cookies [HTTPX::Plugins::Cookies::Jar, nil] A jar from {.cookie_jar}. Responses are not cached with it.
      def request(verb, url, body: nil, cookies: nil, headers: {}, proxy_url: nil, query: nil, read_timeout: nil)
        options = { headers: }
        options[:params] = query if query.present?
        options[:timeout] = { read_timeout:, total_request_timeout: TIMEOUTS[:connect_timeout] + read_timeout } if read_timeout

        # Like HTTParty, hashes are form-encoded regardless of the Content-Type header
        if body.is_a?(Hash)
          options[:form] = body if body.present?
        elsif body.present?
          options[:body] = body
        end

        client = session(proxy_url.presence, cookies: !cookies.nil?)
        client = client.with(cookies:) if cookies
        response = client.request(verb.to_s.upcase, url, **options)
        client.cookies.each { |cookie| cookies.set(cookie) } if cookies
        raise response.error if response.is_a?(HTTPX::ErrorResponse)

        Response.new(response)
      end

      # Rebuilds sessions on their next request, e.g. after the cache or logger changes.
      def reset = @sessions.clear

      private

      def framework_logger
        if defined?(::Rails) && ::Rails.respond_to?(:logger)
          ::Rails.logger
        elsif defined?(::Hanami) && ::Hanami.respond_to?(:app?) && ::Hanami.app?
          ::Hanami.app['logger']
        end
      end

      # Sessions own their connection pool, so they are built once (per proxy) and reused
      def session(proxy_url, cookies: false)
        @sessions.compute_if_absent([proxy_url, cookies]) do
          session = HTTPX.plugin(:brotli).plugin(Zstd).plugin(:follow_redirects)
          session = if cookies
                      session.plugin(:cookies)
                    else
                      session.plugin(:response_cache, response_cache_store: CacheStore.new(cache)).plugin(Revalidation)
                    end
          session = session.plugin(SafeRetries).with(close_on_fork: true, headers: { 'user-agent' => USER_AGENT }, timeout: TIMEOUTS)

          logger = self.logger
          session = session.with(debug: LogDevice.new(logger), debug_level: 2) if logger.level <= ::Logger::DEBUG

          proxy_url ? session.plugin(:proxy).with(proxy: { uri: proxy_url }) : session
        end
      end
    end
  end
end
