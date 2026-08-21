class MogadraOidc::TokenVerifier
  class Error < StandardError; end

  MAX_JWKS_BYTES = 1.megabyte
  ALLOWED_ALGORITHMS = ['RS256'].freeze
  BACKCHANNEL_LOGOUT_EVENT = 'http://schemas.openid.net/event/backchannel-logout'.freeze

  def initialize(configuration: MogadraOidc::Configuration.new)
    @configuration = configuration
  end

  def verify_login!(token, expected_nonce:)
    claims = decode_and_verify(token, required_claims: %w[exp iat iss aud sub nonce])
    raise Error, 'OIDC nonce mismatch' unless secure_equal?(claims['nonce'], expected_nonce)
    raise Error, 'OIDC email is not verified' unless claims['email_verified'] == true
    raise Error, 'OIDC email is missing' if claims['email'].to_s.strip.blank?

    claims
  end

  def verify_backchannel_logout!(token) # rubocop:disable Metrics/CyclomaticComplexity
    claims = decode_and_verify(token, required_claims: %w[iat iss aud events jti])
    events = claims['events']
    raise Error, 'Invalid back-channel logout event' unless events.is_a?(Hash) && events.key?(BACKCHANNEL_LOGOUT_EVENT)
    raise Error, 'Back-channel logout token must not contain nonce' if claims.key?('nonce')
    raise Error, 'Back-channel logout token is stale' if claims['iat'].to_i < 5.minutes.ago.to_i
    raise Error, 'Back-channel logout token needs a subject or session ID' if claims['sub'].blank? && claims['sid'].blank?
    raise Error, 'Back-channel logout token was already used' unless reserve_logout_token!(claims)

    claims
  end

  private

  attr_reader :configuration

  def decode_and_verify(token, required_claims:)
    header, key = verification_context(token)
    JWT.decode(
      token,
      key,
      true,
      algorithm: header['alg'],
      verify_iss: true,
      iss: configuration.issuer,
      verify_aud: true,
      aud: configuration.client_id,
      verify_expiration: true,
      verify_not_before: true,
      required_claims: required_claims,
      leeway: 30
    ).first
  rescue JWT::DecodeError, JWT::JWKError, JSON::ParserError => e
    raise Error, "OIDC token verification failed: #{e.class}"
  end

  def verification_context(token)
    header = JWT.decode(token, nil, false).last
    raise Error, 'Unsupported OIDC signing algorithm' unless ALLOWED_ALGORITHMS.include?(header['alg'])
    raise Error, 'OIDC token key ID is missing' if header['kid'].blank?

    [header, JWT::JWK.import(find_jwk(header['kid'])).public_key]
  end

  def find_jwk(kid)
    key = jwks.fetch('keys', []).find { |candidate| secure_equal?(candidate['kid'], kid) }
    return key if key

    Rails.cache.delete(jwks_cache_key)
    key = jwks.fetch('keys', []).find { |candidate| secure_equal?(candidate['kid'], kid) }
    raise Error, 'OIDC signing key was not found' unless key

    key
  end

  def jwks
    Rails.cache.fetch(jwks_cache_key, expires_in: 5.minutes) { fetch_jwks }
  end

  def fetch_jwks
    uri = URI.parse(configuration.jwks_uri)
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 8) do |http|
      http.request(Net::HTTP::Get.new(uri))
    end
    raise Error, "OIDC JWKS endpoint returned HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)
    raise Error, 'OIDC JWKS response was too large' if response.body.to_s.bytesize > MAX_JWKS_BYTES

    JSON.parse(response.body)
  rescue URI::InvalidURIError, SocketError, SystemCallError, Timeout::Error => e
    raise Error, "OIDC JWKS request failed: #{e.class}"
  end

  def jwks_cache_key
    "mogadra_oidc:jwks:#{Digest::SHA256.hexdigest(configuration.issuer)}"
  end

  def reserve_logout_token!(claims)
    digest = Digest::SHA256.hexdigest("#{claims.fetch('iss')}\0#{claims.fetch('jti')}")
    ::Redis::Alfred.set("mogadra_oidc:logout_jti:#{digest}", true, nx: true, ex: 10.minutes.to_i)
  end

  def secure_equal?(left, right)
    left_value = left.to_s
    right_value = right.to_s
    return false if left_value.blank? || right_value.blank?

    ActiveSupport::SecurityUtils.secure_compare(
      Digest::SHA256.hexdigest(left_value),
      Digest::SHA256.hexdigest(right_value)
    )
  end
end
