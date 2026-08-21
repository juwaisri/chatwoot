class MogadraOidc::Client
  class Error < StandardError; end

  MAX_RESPONSE_BYTES = 1.megabyte

  def initialize(configuration: MogadraOidc::Configuration.new)
    @configuration = configuration
  end

  def authorization_url(state:, nonce:, code_challenge:)
    query = {
      client_id: configuration.client_id,
      redirect_uri: configuration.callback_url,
      response_type: 'code',
      scope: 'openid email profile',
      state: state,
      nonce: nonce,
      code_challenge: code_challenge,
      code_challenge_method: 'S256'
    }

    "#{configuration.authorization_endpoint}?#{query.to_query}"
  end

  def exchange_code(code:, code_verifier:)
    response = post_form(
      configuration.token_endpoint,
      grant_type: 'authorization_code',
      client_id: configuration.client_id,
      client_secret: configuration.client_secret,
      redirect_uri: configuration.callback_url,
      code: code,
      code_verifier: code_verifier
    )
    payload = parse_json(response)
    raise Error, 'OIDC token response did not contain an ID token' if payload['id_token'].blank?

    payload
  end

  private

  attr_reader :configuration

  def post_form(url, values)
    uri = URI.parse(url)
    request = Net::HTTP::Post.new(uri)
    request.set_form_data(values)

    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 8) do |http|
      http.request(request)
    end
    raise Error, "OIDC token endpoint returned HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)
    raise Error, 'OIDC token response was too large' if response.body.to_s.bytesize > MAX_RESPONSE_BYTES

    response
  rescue URI::InvalidURIError, SocketError, SystemCallError, Timeout::Error => e
    raise Error, "OIDC token exchange failed: #{e.class}"
  end

  def parse_json(response)
    JSON.parse(response.body)
  rescue JSON::ParserError
    raise Error, 'OIDC token endpoint returned invalid JSON'
  end
end
