class MogadraOidc::Configuration
  class Error < StandardError; end

  def enabled?
    ActiveModel::Type::Boolean.new.cast(ENV.fetch('MOGADRA_OIDC_ENABLED', false))
  end

  def enforce_local_login?
    ActiveModel::Type::Boolean.new.cast(ENV.fetch('MOGADRA_OIDC_ENFORCE_LOCAL_LOGIN', false))
  end

  def show_local_login?
    ActiveModel::Type::Boolean.new.cast(ENV.fetch('MOGADRA_OIDC_SHOW_LOCAL_LOGIN', true))
  end

  def issuer
    @issuer ||= validated_issuer
  end

  def client_id
    required_env('MOGADRA_OIDC_CLIENT_ID')
  end

  def client_secret
    required_env('MOGADRA_OIDC_CLIENT_SECRET')
  end

  def frontend_url
    @frontend_url ||= begin
      uri = URI.parse(required_env('FRONTEND_URL'))
      raise Error, 'FRONTEND_URL must use HTTPS' unless uri.is_a?(URI::HTTPS)

      uri.to_s.delete_suffix('/')
    rescue URI::InvalidURIError
      raise Error, 'FRONTEND_URL is invalid'
    end
  end

  def callback_url
    "#{frontend_url}/auth/mogadra_oidc/callback"
  end

  def authorization_endpoint
    "#{issuer}/protocol/openid-connect/auth"
  end

  def token_endpoint
    "#{issuer}/protocol/openid-connect/token"
  end

  def jwks_uri
    "#{issuer}/protocol/openid-connect/certs"
  end

  def end_session_endpoint
    "#{issuer}/protocol/openid-connect/logout"
  end

  def valid_return_path(value)
    path = value.to_s
    return '/app' unless path.start_with?('/app')
    return '/app' if path.start_with?('//') || path.include?('\\')

    path
  end

  def ready?
    enabled? && issuer.present? && client_id.present? && client_secret.present?
  rescue Error
    false
  end

  private

  def validated_issuer
    uri = URI.parse(required_env('MOGADRA_OIDC_ISSUER'))
    unless uri.is_a?(URI::HTTPS) && uri.host.present? && uri.userinfo.nil? && uri.query.nil? && uri.fragment.nil?
      raise Error, 'MOGADRA_OIDC_ISSUER must be an HTTPS origin and path'
    end

    uri.to_s.delete_suffix('/')
  rescue URI::InvalidURIError
    raise Error, 'MOGADRA_OIDC_ISSUER is invalid'
  end

  def required_env(name)
    value = ENV.fetch(name, '').to_s.strip
    raise Error, "#{name} is required" if value.blank?

    value
  end
end
